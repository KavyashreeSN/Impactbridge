import List "mo:core/List";
import Map "mo:core/Map";
import Nat "mo:core/Nat";
import Principal "mo:core/Principal";
import Text "mo:core/Text";
import Auth "../lib/Auth";
import ProposalSlot "../lib/ProposalSlot";
import Types "../types";

// Project and proposal rules. Amounts are stored units, not ledger transfers.
// Approving a proposal records which submission the corporate selected.
module {
  public let maxTitle : Nat = 120;
  public let maxDescription : Nat = 2000;
  public let maxLocation : Nat = 120;
  public let maxFunding : Nat = 1_000_000_000_000_000;
  // Ten years of 365 days, in nanoseconds. The span is `end - start`.
  public let maxDuration : Int = 315_360_000_000_000_000;
  public let maxPage : Nat = 20;
  public let maxProjectsPerCorporate : Nat = 100;
  public let maxProposalsPerProject : Nat = 100;
  public let maxProposalsPerNgo : Nat = 100;

  // Pages walk ascending ids. `cursor` excludes that id and every smaller id.
  // The first page uses a null cursor. `next` is the last returned id when a
  // later match exists, and null when this page exhausted the matches.
  // Passing `next` back as `cursor` does not skip or repeat a record.
  public func createProject(
    directory : Types.DirectoryState,
    registry : Types.RegistryState,
    caller : Principal,
    input : Types.ProjectInput,
    now : Int,
  ) : Types.ProjectIdResult {
    switch (requireRole(directory, caller, #corporate, #notCorporate)) {
      case (#err(error)) { #err(error) };
      case (#ok) {
        switch (validateProject(input)) {
          case (#err(error)) { #err(error) };
          case (#ok) {
            if (countProjects(registry, caller) >= maxProjectsPerCorporate) {
              #err(#limitReached);
            } else {
              let id = registry.nextProjectId;
              registry.nextProjectId += 1;
              registry.projects.add(
                id,
                {
                  id;
                  creator = caller;
                  title = input.title;
                  description = input.description;
                  location = input.location;
                  category = input.category;
                  fundingGoal = input.fundingGoal;
                  start = input.start;
                  end = input.end;
                  status = #active;
                  createdAt = now;
                  updatedAt = now;
                  completedAt = null;
                  cancelledAt = null;
                  approvedProposalId = null;
                },
              );
              #ok(id);
            };
          };
        };
      };
    };
  };

  public func submitProposal(
    directory : Types.DirectoryState,
    registry : Types.RegistryState,
    caller : Principal,
    projectId : Nat,
    input : Types.ProposalInput,
    now : Int,
  ) : Types.ProjectIdResult {
    switch (requireRole(directory, caller, #ngo, #notNgo)) {
      case (#err(error)) { #err(error) };
      case (#ok) {
        switch (registry.projects.get(projectId)) {
          case null { #err(#notFound) };
          case (?project) {
            if (project.status != #active) {
              #err(#projectNotOpen);
            } else {
              switch (validateProposal(input, project.fundingGoal)) {
                case (#err(error)) { #err(error) };
                case (#ok) {
                  let slot : ProposalSlot.Slot = { projectId; owner = caller };
                  switch (registry.proposalByProjectOwner.get(slot)) {
                    case (?_) { #err(#duplicateProposal) };
                    case null {
                      if (
                        countProposals(registry, func(proposal) { proposal.projectId == projectId }) >= maxProposalsPerProject
                        or countProposals(registry, func(proposal) { proposal.owner == caller }) >= maxProposalsPerNgo
                      ) {
                        #err(#limitReached);
                      } else {
                        let id = registry.nextProposalId;
                        registry.nextProposalId += 1;
                        registry.proposals.add(
                          id,
                          {
                            id;
                            projectId;
                            owner = caller;
                            title = input.title;
                            description = input.description;
                            location = input.location;
                            category = input.category;
                            requestedAmount = input.requestedAmount;
                            start = input.start;
                            end = input.end;
                            status = #proposed;
                            createdAt = now;
                            decision = null;
                          },
                        );
                        registry.proposalByProjectOwner.add(slot, id);
                        #ok(id);
                      };
                    };
                  };
                };
              };
            };
          };
        };
      };
    };
  };

  public func approveProposal(
    registry : Types.RegistryState,
    caller : Principal,
    proposalId : Nat,
    now : Int,
  ) : Types.ProjectOutcome {
    switch (ownedProposal(registry, caller, proposalId)) {
      case (#err(error)) { #err(error) };
      case (#ok(proposal, project)) {
        if (project.status != #active) {
          #err(#projectNotOpen);
        } else if (proposal.status != #proposed) {
          #err(#invalidTransition);
        } else if (project.approvedProposalId != null) {
          #err(#proposalAlreadyApproved);
        } else {
          ignore registry.proposals.replace(
            proposal.id,
            {
              proposal with
              status = #approved;
              decision = ?{
                by = caller;
                at = now;
                outcome = #approved;
              };
            },
          );
          ignore registry.projects.replace(
            project.id,
            {
              project with
              updatedAt = now;
              approvedProposalId = ?proposal.id;
            },
          );
          #ok(());
        };
      };
    };
  };

  public func rejectProposal(
    registry : Types.RegistryState,
    caller : Principal,
    proposalId : Nat,
    now : Int,
  ) : Types.ProjectOutcome {
    switch (ownedProposal(registry, caller, proposalId)) {
      case (#err(error)) { #err(error) };
      case (#ok(proposal, _)) {
        if (proposal.status != #proposed) {
          #err(#invalidTransition);
        } else {
          ignore registry.proposals.replace(
            proposal.id,
            {
              proposal with
              status = #rejected;
              decision = ?{
                by = caller;
                at = now;
                outcome = #rejected;
              };
            },
          );
          #ok(());
        };
      };
    };
  };

  public func completeProject(
    registry : Types.RegistryState,
    caller : Principal,
    projectId : Nat,
    now : Int,
  ) : Types.ProjectOutcome {
    switch (activeProject(registry, projectId)) {
      case (#err(error)) { #err(error) };
      case (#ok(project)) {
        if (caller.isAnonymous()) {
          #err(#anonymous);
        } else if (project.creator != caller) {
          #err(#notOwner);
        } else {
          ignore registry.projects.replace(
            project.id,
            {
              project with
              status = #completed;
              updatedAt = now;
              completedAt = ?now;
            },
          );
          #ok(());
        };
      };
    };
  };

  public func cancelProject(
    directory : Types.DirectoryState,
    registry : Types.RegistryState,
    caller : Principal,
    projectId : Nat,
    now : Int,
  ) : Types.ProjectOutcome {
    switch (activeProject(registry, projectId)) {
      case (#err(error)) { #err(error) };
      case (#ok(project)) {
        if (caller.isAnonymous()) {
          #err(#anonymous);
        } else if (project.creator != caller and not isAdmin(directory, caller)) {
          #err(#notOwner);
        } else {
          ignore registry.projects.replace(
            project.id,
            {
              project with
              status = #cancelled;
              updatedAt = now;
              cancelledAt = ?now;
            },
          );
          #ok(());
        };
      };
    };
  };

  public func getProject(registry : Types.RegistryState, id : Nat) : ?Types.Project {
    registry.projects.get(id);
  };

  public func getProposal(registry : Types.RegistryState, id : Nat) : ?Types.Proposal {
    registry.proposals.get(id);
  };

  public func listProjects(
    registry : Types.RegistryState,
    cursor : ?Nat,
    limit : Nat,
  ) : Types.ProjectPageResult {
    page(
      registry.nextProjectId,
      cursor,
      limit,
      func(id : Nat) : ?Types.Project { registry.projects.get(id) },
      func(_project : Types.Project) : Bool { true },
    );
  };

  public func listProjectsByCorporate(
    registry : Types.RegistryState,
    corporate : Principal,
    cursor : ?Nat,
    limit : Nat,
  ) : Types.ProjectPageResult {
    page(
      registry.nextProjectId,
      cursor,
      limit,
      func(id : Nat) : ?Types.Project { registry.projects.get(id) },
      func(project : Types.Project) : Bool { project.creator == corporate },
    );
  };

  public func listProposalsByProject(
    registry : Types.RegistryState,
    projectId : Nat,
    cursor : ?Nat,
    limit : Nat,
  ) : Types.ProposalPageResult {
    switch (validatePage(limit)) {
      case (#err(error)) { #err(error) };
      case (#ok) {
        switch (registry.projects.get(projectId)) {
          case null { #err(#notFound) };
          case (?_) {
            page(
              registry.nextProposalId,
              cursor,
              limit,
              func(id : Nat) : ?Types.Proposal { registry.proposals.get(id) },
              func(proposal : Types.Proposal) : Bool { proposal.projectId == projectId },
            );
          };
        };
      };
    };
  };

  public func listProposalsByNgo(
    registry : Types.RegistryState,
    ngo : Principal,
    cursor : ?Nat,
    limit : Nat,
  ) : Types.ProposalPageResult {
    page(
      registry.nextProposalId,
      cursor,
      limit,
      func(id : Nat) : ?Types.Proposal { registry.proposals.get(id) },
      func(proposal : Types.Proposal) : Bool { proposal.owner == ngo },
    );
  };

  public func listApprovedProposals(
    registry : Types.RegistryState,
    cursor : ?Nat,
    limit : Nat,
  ) : Types.ProposalPageResult {
    page(
      registry.nextProposalId,
      cursor,
      limit,
      func(id : Nat) : ?Types.Proposal { registry.proposals.get(id) },
      func(proposal : Types.Proposal) : Bool { proposal.status == #approved },
    );
  };

  func requireRole(
    directory : Types.DirectoryState,
    caller : Principal,
    expected : Types.Role,
    mismatch : Types.ProjectError,
  ) : Types.ProjectOutcome {
    if (caller.isAnonymous()) {
      #err(#anonymous);
    } else {
      switch (Auth.roleOf(directory, caller)) {
        case (?role) { if (role == expected) { #ok(()) } else { #err(mismatch) } };
        case null { #err(mismatch) };
      };
    };
  };

  func isAdmin(directory : Types.DirectoryState, caller : Principal) : Bool {
    switch (Auth.roleOf(directory, caller)) {
      case (?#admin) { true };
      case _ { false };
    };
  };

  func ownedProposal(
    registry : Types.RegistryState,
    caller : Principal,
    proposalId : Nat,
  ) : { #ok : (Types.Proposal, Types.Project); #err : Types.ProjectError } {
    if (caller.isAnonymous()) {
      #err(#anonymous);
    } else {
      switch (registry.proposals.get(proposalId)) {
        case null { #err(#notFound) };
        case (?proposal) {
          switch (registry.projects.get(proposal.projectId)) {
            case null { #err(#notFound) };
            case (?project) {
              if (project.creator != caller) { #err(#notOwner) } else { #ok(proposal, project) };
            };
          };
        };
      };
    };
  };

  func activeProject(
    registry : Types.RegistryState,
    projectId : Nat,
  ) : { #ok : Types.Project; #err : Types.ProjectError } {
    switch (registry.projects.get(projectId)) {
      case null { #err(#notFound) };
      case (?project) {
        if (project.status != #active) { #err(#invalidTransition) } else { #ok(project) };
      };
    };
  };

  func validateProject(input : Types.ProjectInput) : Types.ProjectOutcome {
    switch (validateText(input.title, maxTitle, #invalidTitle)) {
      case (#err(error)) { #err(error) };
      case (#ok) {
        switch (validateText(input.description, maxDescription, #invalidDescription)) {
          case (#err(error)) { #err(error) };
          case (#ok) {
            switch (validateText(input.location, maxLocation, #invalidLocation)) {
              case (#err(error)) { #err(error) };
              case (#ok) {
                switch (validateFunding(input.fundingGoal)) {
                  case (#err(error)) { #err(error) };
                  case (#ok) { validateDuration(input.start, input.end) };
                };
              };
            };
          };
        };
      };
    };
  };

  func validateProposal(input : Types.ProposalInput, fundingGoal : Nat) : Types.ProjectOutcome {
    switch (validateText(input.title, maxTitle, #invalidTitle)) {
      case (#err(error)) { #err(error) };
      case (#ok) {
        switch (validateText(input.description, maxDescription, #invalidDescription)) {
          case (#err(error)) { #err(error) };
          case (#ok) {
            switch (validateText(input.location, maxLocation, #invalidLocation)) {
              case (#err(error)) { #err(error) };
              case (#ok) {
                if (input.requestedAmount == 0 or input.requestedAmount > fundingGoal) {
                  #err(#invalidAmount);
                } else {
                  validateDuration(input.start, input.end);
                };
              };
            };
          };
        };
      };
    };
  };

  func validateText(value : Text, max : Nat, error : Types.ProjectError) : Types.ProjectOutcome {
    let length = value.size();
    if (length == 0 or length > max or not hasVisibleCharacter(value)) {
      #err(error);
    } else {
      #ok(());
    };
  };

  func validateFunding(amount : Nat) : Types.ProjectOutcome {
    if (amount == 0 or amount > maxFunding) { #err(#invalidAmount) } else { #ok(()) };
  };

  func validateDuration(start : Int, end : Int) : Types.ProjectOutcome {
    if (start < 0 or end <= start or end - start > maxDuration) {
      #err(#invalidDuration);
    } else {
      #ok(());
    };
  };

  func hasVisibleCharacter(value : Text) : Bool {
    for (character in value.toIter()) {
      if (character != ' ' and character != '\t' and character != '\n' and character != '\r') {
        return true;
      };
    };
    false;
  };

  func countProjects(registry : Types.RegistryState, creator : Principal) : Nat {
    var count = 0;
    for (project in registry.projects.values()) {
      if (project.creator == creator) { count += 1 };
    };
    count;
  };

  func countProposals(registry : Types.RegistryState, matches : Types.Proposal -> Bool) : Nat {
    var count = 0;
    for (proposal in registry.proposals.values()) {
      if (matches(proposal)) { count += 1 };
    };
    count;
  };

  func validatePage(limit : Nat) : Types.ProjectOutcome {
    if (limit == 0 or limit > maxPage) { #err(#invalidPage) } else { #ok(()) };
  };

  func page<T>(
    nextId : Nat,
    cursor : ?Nat,
    limit : Nat,
    lookup : Nat -> ?T,
    matches : T -> Bool,
  ) : { #ok : { items : [T]; next : ?Nat }; #err : Types.ProjectError } {
    switch (validatePage(limit)) {
      case (#err(error)) { #err(error) };
      case (#ok) {
        let start = switch (cursor) {
          case null { 1 };
          case (?cursorId) {
            if (cursorId >= nextId) { nextId } else { cursorId + 1 };
          };
        };
        let items = List.empty<T>();
        var id = start;
        var taken = 0;
        var last : ?Nat = null;
        while (id < nextId and taken < limit) {
          switch (lookup(id)) {
            case (?value) {
              if (matches(value)) {
                items.add(value);
                taken += 1;
                last := ?id;
              };
            };
            case null {};
          };
          id += 1;
        };
        var more = false;
        while (id < nextId and not more) {
          switch (lookup(id)) {
            case (?value) { if (matches(value)) { more := true } };
            case null {};
          };
          id += 1;
        };
        #ok({
          items = items.toArray();
          next = if (more) { last } else { null };
        });
      };
    };
  };
};
