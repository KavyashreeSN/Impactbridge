import Blob "mo:core/Blob";
import Int "mo:core/Int";
import List "mo:core/List";
import Map "mo:core/Map";
import Nat "mo:core/Nat";
import Nat8 "mo:core/Nat8";
import Nat64 "mo:core/Nat64";
import Principal "mo:core/Principal";
import Text "mo:core/Text";
import Time "mo:core/Time";
import Escrow "Escrow";
import Subaccount "Subaccount";
import Types "../types";

module {
  public let maxTitle : Nat = 120;
  public let maxDescription : Nat = 2000;
  public let maxEvidenceReference : Nat = 2000;
  public let maxEvidenceReferences : Nat = 20;
  public let maxMilestonesPerProposal : Nat = 100;
  public let maxRemarks : Nat = 2000;

  public type ReleaseStep = {
    #err : Types.MilestoneError;
    #done : Types.MilestoneReleaseView;
    #execute : { milestoneId : Nat; ticket : Nat };
  };

  public type Icrc1TransferError = {
    #BadFee : { expected_fee : Nat };
    #BadBurn : { min_burn_amount : Nat };
    #InsufficientFunds : { balance : Nat };
    #TooOld;
    #CreatedInFuture : { ledger_time : Nat64 };
    #Duplicate : { duplicate_of : Nat };
    #TemporarilyUnavailable;
    #GenericError : { error_code : Nat; message : Text };
  };

  public type Icrc1TransferResult = {
    #Ok : Nat;
    #Err : Icrc1TransferError;
  };

  public func empty() : Types.MilestoneState {
    {
      var milestones = Map.empty();
      var milestonesByProject = Map.empty();
      var milestonesByProposal = Map.empty();
      var allocatedByProject = Map.empty();
      var allocatedByProposal = Map.empty();
      var releasedByProject = Map.empty();
      var releasedGrossByProject = Map.empty();
      var nextMilestoneId = 1;
      var releases = Map.empty();
      var releaseBlock = Map.empty();
    };
  };

  public func create(
  directory : Types.DirectoryState,
  registry : Types.RegistryState,
  escrow : Types.EscrowState,
  milestones : Types.MilestoneState,
  caller : Principal,
  proposalId : Nat,
  title : Text,
  description : Text,
  amount : Nat,
  sequence : Nat,
  now : Int,
  ) : Types.MilestoneIdResult {
  if (caller.isAnonymous()) { return #err(#anonymous) };
  switch (directory.users.get(caller)) {
    case null { return #err(#notNgo) };
    case (?profile) { if (profile.role != #ngo) { return #err(#notNgo) } };
  };
  let proposal = switch (registry.proposals.get(proposalId)) {
    case null { return #err(#notFound) };
    case (?value) { value };
  };
  if (proposal.owner != caller) { return #err(#notOwner) };
  if (proposal.status != #approved) { return #err(#proposalNotApproved) };
  let project = switch (registry.projects.get(proposal.projectId)) {
    case null { return #err(#notFound) };
    case (?value) { value };
  };
  if (project.status != #active) { return #err(#projectNotOpen) };
  if (project.approvedProposalId != ?proposalId) { return #err(#proposalNotApproved) };
  switch (validateText(title, maxTitle, #invalidTitle)) {
    case (#err(error)) { return #err(error) };
    case (#ok) {};
  };
  switch (validateText(description, maxDescription, #invalidDescription)) {
    case (#err(error)) { return #err(error) };
    case (#ok) {};
  };
  if (amount == 0 or amount > proposal.requestedAmount) { return #err(#invalidAmount) };
  if (sequence == 0) { return #err(#invalidSequence) };
  if (countByProposal(milestones, proposalId) >= maxMilestonesPerProposal) { return #err(#limitReached) };
  if (hasSequence(milestones, proposalId, sequence)) { return #err(#duplicateSequence) };
  let proposalAllocated = allocated(milestones, proposalId);
  let nextProposalAllocated = switch (checkedAdd(proposalAllocated, amount)) {
    case null { return #err(#allocationExceeded) };
    case (?value) { value };
  };
  if (nextProposalAllocated > proposal.requestedAmount) { return #err(#allocationExceeded) };
  let projectAllocation = projectAllocated(milestones, proposal.projectId);
  let nextProjectAllocation = switch (checkedAdd(projectAllocation, amount)) {
    case null { return #err(#escrowExceeded) };
    case (?value) { value };
  };
  if (nextProjectAllocation > Escrow.deposited(escrow, project.id)) { return #err(#escrowExceeded) };
  let id = milestones.nextMilestoneId;
  milestones.nextMilestoneId += 1;
  let milestone : Types.Milestone = {
    id;
    projectId = proposal.projectId;
    proposalId;
    sequence;
    title;
    description;
    amount;
    status = #proposed;
    createdAt = now;
    updatedAt = now;
    planDecision = null;
    evidence = null;
    evidenceDecision = null;
  };
  milestones.milestones.add(id, milestone);
  addIndex(milestones.milestonesByProject, proposal.projectId, id);
  addIndex(milestones.milestonesByProposal, proposalId, id);
  replaceMap(milestones.allocatedByProposal, proposalId, nextProposalAllocated);
  replaceMap(milestones.allocatedByProject, proposal.projectId, nextProjectAllocation);
  #ok(id);
};

  public func update(
    directory : Types.DirectoryState,
    registry : Types.RegistryState,
    milestones : Types.MilestoneState,
    caller : Principal,
    milestoneId : Nat,
    title : Text,
    description : Text,
    amount : Nat,
    sequence : Nat,
    now : Int,
  ) : Types.MilestoneOutcome {
    let (milestone, proposal) = switch (ownedNgoMilestone(directory, registry, milestones, caller, milestoneId)) {
      case (#err(error)) { return #err(error) };
      case (#ok(value)) { value };
    };
    if (milestone.status != #proposed and milestone.status != #planRejected) { return #err(#invalidTransition) };
    if (amount == 0 or amount > proposal.requestedAmount) { return #err(#invalidAmount) };
    if (sequence == 0) { return #err(#invalidSequence) };
    if (hasSequenceOther(milestones, proposal.id, sequence, milestoneId)) { return #err(#duplicateSequence) };
    switch (validateText(title, maxTitle, #invalidTitle)) {
      case (#err(error)) { return #err(error) };
      case (#ok) {};
    };
    switch (validateText(description, maxDescription, #invalidDescription)) {
      case (#err(error)) { return #err(error) };
      case (#ok) {};
    };
    let oldAllocated = allocated(milestones, proposal.id);
    if (oldAllocated < milestone.amount) { return #err(#invalidTransition) };
    let next = oldAllocated - milestone.amount;
    let nextProposal = switch (checkedAdd(next, amount)) {
      case null { return #err(#allocationExceeded) };
      case (?value) { value };
    };
    if (nextProposal > proposal.requestedAmount) { return #err(#allocationExceeded) };
    let oldProject = projectAllocated(milestones, milestone.projectId);
    if (oldProject < milestone.amount) { return #err(#invalidTransition) };
    let remainingProjectAllocation = oldProject - milestone.amount;
    let nextProjectAllocation = switch (checkedAdd(remainingProjectAllocation, amount)) {
      case null { return #err(#allocationExceeded) };
      case (?value) { value };
    };
    let updated = {
      milestone with
      title;
      description;
      amount;
      sequence;
      updatedAt = now;
      status = #proposed;
    };
    ignore milestones.milestones.replace(milestoneId, updated);
    replaceMap(milestones.allocatedByProposal, proposal.id, nextProposal);
    replaceMap(milestones.allocatedByProject, milestone.projectId, nextProjectAllocation);
    #ok(());
  };

  public func remove(
    directory : Types.DirectoryState,
    registry : Types.RegistryState,
    milestones : Types.MilestoneState,
    caller : Principal,
    milestoneId : Nat,
    now : Int,
  ) : Types.MilestoneOutcome {
    let (milestone, proposal) = switch (ownedNgoMilestone(directory, registry, milestones, caller, milestoneId)) {
      case (#err(error)) { return #err(error) };
      case (#ok(value)) { value };
    };
    if (milestone.status != #proposed and milestone.status != #planRejected) { return #err(#invalidTransition) };
    let proposalAllocated = allocated(milestones, proposal.id);
    let projectAllocatedValue = projectAllocated(milestones, milestone.projectId);
    if (proposalAllocated < milestone.amount or projectAllocatedValue < milestone.amount) { return #err(#invalidTransition) };
    ignore milestones.milestones.replace(milestoneId, { milestone with status = #deleted; updatedAt = now });
    replaceMap(milestones.allocatedByProposal, proposal.id, proposalAllocated - milestone.amount);
    replaceMap(milestones.allocatedByProject, milestone.projectId, projectAllocatedValue - milestone.amount);
    #ok(());
  };

  public func approvePlan(
    directory : Types.DirectoryState,
    registry : Types.RegistryState,
    milestones : Types.MilestoneState,
    caller : Principal,
    proposalId : Nat,
    remarks : ?Text,
    now : Int,
  ) : Types.MilestoneOutcome {
    let (project, _proposal) = switch (corporateProposal(directory, registry, caller, proposalId)) {
      case (#err(error)) { return #err(error) };
      case (#ok(value)) { value };
    };
    if (project.status != #active) { return #err(#projectNotOpen) };
    if (countByProposal(milestones, proposalId) == 0) { return #err(#invalidTransition) };
    switch (validateRemarks(remarks)) {
      case (#err(error)) { return #err(error) };
      case (#ok) {};
    };
    switch (proposalMilestoneStatus(milestones, proposalId)) {
      case (#notFound) { return #err(#notFound) };
      case (#invalid) { return #err(#invalidTransition) };
      case (#valid) {
        applyPlanDecision(milestones, proposalId, caller, now, remarks, #approved);
        #ok(());
      };
    };
  };

  public func rejectPlan(
    directory : Types.DirectoryState,
    registry : Types.RegistryState,
    milestones : Types.MilestoneState,
    caller : Principal,
    proposalId : Nat,
    remarks : ?Text,
    now : Int,
  ) : Types.MilestoneOutcome {
    let (project, _proposal) = switch (corporateProposal(directory, registry, caller, proposalId)) {
      case (#err(error)) { return #err(error) };
      case (#ok(value)) { value };
    };
    if (project.status != #active) { return #err(#projectNotOpen) };
    if (countByProposal(milestones, proposalId) == 0) { return #err(#invalidTransition) };
    switch (validateRemarks(remarks)) {
      case (#err(error)) { return #err(error) };
      case (#ok) {};
    };
    switch (proposalMilestoneStatus(milestones, proposalId)) {
      case (#notFound) { return #err(#notFound) };
      case (#invalid) { return #err(#invalidTransition) };
      case (#valid) {
        applyPlanDecision(milestones, proposalId, caller, now, remarks, #rejected);
        #ok(());
      };
    };
  };

  public func submitEvidence(
    directory : Types.DirectoryState,
    registry : Types.RegistryState,
    milestones : Types.MilestoneState,
    caller : Principal,
    milestoneId : Nat,
    references : [Text],
    details : ?Text,
    now : Int,
  ) : Types.MilestoneOutcome {
    let (milestone, _proposal) = switch (ownedNgoMilestone(directory, registry, milestones, caller, milestoneId)) {
      case (#err(error)) { return #err(error) };
      case (#ok(value)) { value };
    };
    if (milestone.status != #planApproved and milestone.status != #evidenceRejected) { return #err(#invalidTransition) };
    if (references.size() == 0 or references.size() > maxEvidenceReferences) { return #err(#invalidEvidence) };
    for (reference in references.values()) {
      if (not isVisible(reference) or reference.size() > maxEvidenceReference) { return #err(#invalidEvidence) };
    };
    switch (details) {
      case (?value) { if (not isVisible(value) or value.size() > maxDescription) { return #err(#invalidEvidence) } };
      case null {};
    };
    ignore milestones.milestones.replace(
      milestoneId,
      {
        milestone with
        status = #evidenceSubmitted;
        updatedAt = now;
        evidence = ?{
          references;
          details;
          submittedBy = caller;
          submittedAt = now;
        };
        evidenceDecision = null;
      },
    );
    #ok(());
  };

  public func decideEvidence(
    directory : Types.DirectoryState,
    registry : Types.RegistryState,
    milestones : Types.MilestoneState,
    caller : Principal,
    milestoneId : Nat,
    approved : Bool,
    remarks : ?Text,
    now : Int,
  ) : Types.MilestoneOutcome {
    let (milestone, project) = switch (corporateMilestone(directory, registry, milestones, caller, milestoneId)) {
      case (#err(error)) { return #err(error) };
      case (#ok(value)) { value };
    };
    if (project.status != #active) { return #err(#projectNotOpen) };
    if (milestone.status != #evidenceSubmitted) { return #err(#invalidTransition) };
    switch (validateRemarks(remarks)) {
      case (#err(error)) { return #err(error) };
      case (#ok) {};
    };
    let nextStatus = if (approved) { #completed } else { #evidenceRejected };
    ignore milestones.milestones.replace(
      milestoneId,
      {
        milestone with
        status = nextStatus;
        updatedAt = now;
        evidenceDecision = ?{
          by = caller;
          at = now;
          outcome = if (approved) { #approved } else { #rejected };
          remarks;
        };
      },
    );
    #ok(());
  };
  public func beginRelease(
    directory : Types.DirectoryState,
    registry : Types.RegistryState,
    escrow : Types.EscrowState,
    milestones : Types.MilestoneState,
    caller : Principal,
    milestoneId : Nat,
    now : Int,
  ) : ReleaseStep {
    if (caller.isAnonymous()) { #err(#anonymous) } else {
      switch (directory.users.get(caller)) {
        case null { #err(#notCorporate) };
        case (?profile) { if (profile.role != #corporate) { #err(#notCorporate) } else {
           switch (milestones.milestones.get(milestoneId)) {
             case null { #err(#notFound) };
             case (?milestone) {
               switch (registry.projects.get(milestone.projectId)) {
                 case null { #err(#notFound) };
                 case (?project) {
                   if (project.creator != caller) { #err(#notOwner) } else {
                     switch (registry.proposals.get(milestone.proposalId)) {
                       case null { #err(#notFound) };
                       case (?proposal) {
                         if (proposal.status != #approved) { #err(#proposalNotApproved) } else {
                           switch (milestone.status) {
                             case (#released) {
                               switch (milestones.releases.get(milestoneId)) {
                                 case (?release) {
                                   switch (release.blockIndex) {
                                     case (?block) { #done({ milestoneId; blockIndex = block }) };
                                     case null { #err(#notFound) };
                                   };
                                 };
                                 case null { #err(#notFound) };
                               };
                             };
                             case (#completed) {
                               beginReleaseIntent(escrow, milestones, caller, milestone, proposal, now);
                             };
                             case (#releaseUnresolved) {
                               beginReleaseIntent(escrow, milestones, caller, milestone, proposal, now);
                             };
                             case (#releaseRejected) {
                               beginReleaseIntent(escrow, milestones, caller, milestone, proposal, now);
                             };
                             case (#releasePending) { #err(#inProgress) };
                             case (_) { #err(#invalidTransition) };
                           };
                         };
                       };
                     };
                   };
                 };
               };
             };
           };
        } };
      };
    };
  };

  public func freezeFee(
    milestones : Types.MilestoneState,
    milestoneId : Nat,
    ticket : Nat,
    fee : Nat,
  ) : { #ok : Nat; #stale : ReleaseStep } {
    switch (releaseCurrent(milestones, milestoneId, ticket)) {
      case (#stale(step)) { #stale(step) };
      case (#ready(release)) {
        switch (release.fee) {
          case (?frozen) { #ok(frozen) };
          case null {
            ignore milestones.releases.replace(milestoneId, { release with fee = ?fee });
            #ok(fee);
          };
        };
      };
    };
  };

  public func noteTransferSend(
    milestones : Types.MilestoneState,
    milestoneId : Nat,
    ticket : Nat,
  ) : Bool {
    switch (releaseCurrent(milestones, milestoneId, ticket)) {
      case (#stale(_)) { false };
      case (#ready(release)) {
        if (release.fee == null) { false } else {
          ignore milestones.releases.replace(
            milestoneId,
            { release with transferSends = release.transferSends + 1 },
          );
          true;
        };
      };
    };
  };

  public func noteCallLost(
    milestones : Types.MilestoneState,
    milestoneId : Nat,
    ticket : Nat,
  ) : Types.MilestoneReleaseResult {
    switch (releaseCurrent(milestones, milestoneId, ticket)) {
      case (#stale(step)) { stepToReleaseResult(step) };
      case (#ready(release)) {
        ignore milestones.releases.replace(
          milestoneId,
          { release with status = #unresolved; processing = false },
        );
        switch (milestones.milestones.get(milestoneId)) {
          case (?milestone) { ignore milestones.milestones.replace(milestoneId, { milestone with status = #releaseUnresolved; updatedAt = Int.abs(Time.now()) }) };
          case null {};
        };
        #err(#unresolved);
      };
    };
  };

  public func applyTransfer(
    escrow : Types.EscrowState,
    milestones : Types.MilestoneState,
    milestoneId : Nat,
    ticket : Nat,
    result : Icrc1TransferResult,
    now : Int,
  ) : Types.MilestoneReleaseResult {
    switch (releaseCurrent(milestones, milestoneId, ticket)) {
      case (#stale(step)) { stepToReleaseResult(step) };
      case (#ready(release)) {
        switch (release.status) {
          case (#released(block)) { #ok({ milestoneId; blockIndex = block }) };
          case (_) {
            switch (result) {
              case (#Ok(block)) { settleRelease(escrow, milestones, release, block, now) };
              case (#Err(#Duplicate({ duplicate_of }))) { settleRelease(escrow, milestones, release, duplicate_of, now) };
              case (#Err(#TemporarilyUnavailable)) {
                markReleaseUnresolved(milestones, release, now);
                #err(#temporarilyUnavailable);
              };
              case (#Err(#BadFee({ expected_fee }))) {
                markReleaseRejected(milestones, release, "bad fee: " # expected_fee.toText(), now);
                #err(#badFee({ expectedFee = expected_fee }));
              };
              case (#Err(#InsufficientFunds({ balance }))) {
                markReleaseRejected(milestones, release, "insufficient funds", now);
                #err(#insufficientEscrow({ balance }));
              };
              case (#Err(#TooOld)) {
                markReleaseUnresolved(milestones, release, now);
                #err(#unresolved);
              };
              case (#Err(#CreatedInFuture(_))) {
                markReleaseRejected(milestones, release, "created in future", now);
                #err(#ledgerError({ code = 0; message = "created in future" }));
              };
              case (#Err(#BadBurn({ min_burn_amount }))) {
                markReleaseRejected(milestones, release, "bad burn", now);
                #err(#ledgerError({ code = 0; message = "bad burn " # min_burn_amount.toText() }));
              };
              case (#Err(#GenericError({ error_code; message }))) {
                markReleaseRejected(milestones, release, message, now);
                #err(#ledgerError({ code = error_code; message }));
              };
            };
          };
        };
      };
    };
  };

  public func getMilestone(milestones : Types.MilestoneState, milestoneId : Nat) : ?Types.Milestone {
    milestones.milestones.get(milestoneId);
  };

  public func getRelease(milestones : Types.MilestoneState, milestoneId : Nat) : ?Types.MilestoneRelease {
    milestones.releases.get(milestoneId);
  };

  public func listByProject(
    milestones : Types.MilestoneState,
    projectId : Nat,
    cursor : ?Nat,
    limit : Nat,
  ) : Types.MilestonePageResult {
    page(milestones, milestones.nextMilestoneId, cursor, limit, func(id : Nat) : Bool {
      switch (milestones.milestones.get(id)) { case (?milestone) { milestone.projectId == projectId }; case null { false } };
    });
  };

  public func listByProposal(
    milestones : Types.MilestoneState,
    proposalId : Nat,
    cursor : ?Nat,
    limit : Nat,
  ) : Types.MilestonePageResult {
    page(milestones, milestones.nextMilestoneId, cursor, limit, func(id : Nat) : Bool {
      switch (milestones.milestones.get(id)) { case (?milestone) { milestone.proposalId == proposalId }; case null { false } };
    });
  };

  public func allocated(milestones : Types.MilestoneState, proposalId : Nat) : Nat {
    switch (milestones.allocatedByProposal.get(proposalId)) { case null { 0 }; case (?amount) { amount } };
  };

  public func projectAllocated(milestones : Types.MilestoneState, projectId : Nat) : Nat {
    switch (milestones.allocatedByProject.get(projectId)) { case null { 0 }; case (?amount) { amount } };
  };

  public func released(milestones : Types.MilestoneState, projectId : Nat) : Nat {
    switch (milestones.releasedByProject.get(projectId)) { case null { 0 }; case (?amount) { amount } };
  };

  public func releasedGross(milestones : Types.MilestoneState, projectId : Nat) : Nat {
    switch (milestones.releasedGrossByProject.get(projectId)) { case null { 0 }; case (?amount) { amount } };
  };

  public func remainingEscrow(escrow : Types.EscrowState, milestones : Types.MilestoneState, projectId : Nat) : Nat {
    let verified = Escrow.deposited(escrow, projectId);
    let outstanding = projectAllocated(milestones, projectId);
    if (verified < outstanding) { 0 } else { verified - outstanding };
  };

  func settleRelease(
    escrow : Types.EscrowState,
    milestones : Types.MilestoneState,
    release : Types.MilestoneRelease,
    blockIndex : Nat,
    now : Int,
  ) : Types.MilestoneReleaseResult {
    switch (milestones.releaseBlock.get(blockIndex)) {
      case (?ownerId) {
        if (ownerId == release.milestoneId) {
          switch (milestones.releases.get(release.milestoneId)) {
            case (?recorded) {
              switch (recorded.status) {
                case (#released(existing)) { #ok({ milestoneId = release.milestoneId; blockIndex = existing }) };
                case (_) { settleRecord(escrow, milestones, release, blockIndex, now) };
              };
            };
            case null { #err(#notFound) };
          };
        } else { #err(#duplicateBlock) };
      };
      case null { milestones.releaseBlock.add(blockIndex, release.milestoneId); settleRecord(escrow, milestones, release, blockIndex, now) };
    };
  };

  func settleRecord(
    escrow : Types.EscrowState,
    milestones : Types.MilestoneState,
    release : Types.MilestoneRelease,
    blockIndex : Nat,
    now : Int,
  ) : Types.MilestoneReleaseResult {
    switch (milestones.milestones.get(release.milestoneId)) {
      case null { #err(#notFound) };
      case (?milestone) {
        switch (milestone.status) {
          case (#released) {
            #ok({ milestoneId = release.milestoneId; blockIndex });
          };
          case (_) {
            let fee = switch (release.fee) { case (?value) { value }; case null { 0 } };
            switch (checkedAdd(release.amount, fee)) {
              case null { #err(#invalidAmount) };
              case (?gross) {
                if (not Escrow.debit(escrow, release.projectId, gross)) { #err(#insufficientEscrow({ balance = Escrow.deposited(escrow, release.projectId) })) } else {
                  ignore milestones.releases.replace(
                    release.milestoneId,
                    {
                      release with
                      status = #released(blockIndex);
                      processing = false;
                      blockIndex = ?blockIndex;
                      settledAt = ?now;
                    },
                  );
                  ignore milestones.milestones.replace(
                    release.milestoneId,
                    { milestone with status = #released; updatedAt = now },
                  );
                  subtractMap(milestones.allocatedByProject, release.projectId, release.amount);
                  subtractMap(milestones.allocatedByProposal, milestone.proposalId, release.amount);
                  addMap(milestones.releasedByProject, release.projectId, release.amount);
                  addMap(milestones.releasedGrossByProject, release.projectId, gross);
                  #ok({ milestoneId = release.milestoneId; blockIndex });
                };
              };
            };
          };
        };
      };
    };
  };

  func beginReleaseIntent(
              escrow : Types.EscrowState,
              milestones : Types.MilestoneState,
              caller : Principal,
              milestone : Types.Milestone,
              proposal : Types.Proposal,
              now : Int,
            ) : ReleaseStep {
              switch (escrow.ledger) {
                case null { #err(#ledgerNotConfigured) };
                case (?ledger) {
                  switch (milestones.releases.get(milestone.id)) {
                    case (?existing) {
                      if (existing.processing) { #err(#inProgress) } else {
                        startRelease(milestones, milestone, existing, ledger, caller, now);
                      };
                    };
                    case null {
                      let release : Types.MilestoneRelease = {
                        milestoneId = milestone.id;
                        projectId = milestone.projectId;
                        destination = proposal.owner;
                        amount = milestone.amount;
                        fee = null;
                        memo = releaseMemo(milestone.id);
                        createdAtTime = Int.abs(now).toNat64();
                        ledger;
                        status = #prepared;
                        processing = false;
                        attempt = 0;
                        transferSends = 0;
                        blockIndex = null;
                        initiatedBy = caller;
                        initiatedAt = now;
                        settledAt = null;
                      };
                      milestones.releases.add(milestone.id, release);
                      startRelease(milestones, milestone, release, ledger, caller, now);
                    };
                  };
                };
              };
            };

            func startRelease(
              milestones : Types.MilestoneState,
              milestone : Types.Milestone,
              release : Types.MilestoneRelease,
              _ledger : Principal,
              caller : Principal,
              now : Int,
            ) : ReleaseStep {
              let ticket = release.attempt + 1;
              ignore milestones.releases.replace(
                milestone.id,
                {
                  release with
                  status = #pending;
                  processing = true;
                  attempt = ticket;
                  initiatedBy = caller;
                },
              );
              ignore milestones.milestones.replace(
                milestone.id,
                { milestone with status = #releasePending; updatedAt = now },
              );
              #execute({ milestoneId = milestone.id; ticket });
            };

            func releaseCurrent(
              milestones : Types.MilestoneState,
              milestoneId : Nat,
              ticket : Nat,
            ) : {
              #ready : Types.MilestoneRelease;
              #stale : ReleaseStep;
            } {
              switch (milestones.releases.get(milestoneId)) {
                case null { #stale(#err(#notFound)) };
                case (?release) {
                  if (release.attempt != ticket) {
                    switch (release.status) {
                      case (#released(block)) { #stale(#done({ milestoneId; blockIndex = block })) };
                      case (_) { #stale(#err(#inProgress)) };
                    };
                  } else { #ready(release) };
                };
              };
            };

            func stepToReleaseResult(step : ReleaseStep) : Types.MilestoneReleaseResult {
              switch (step) {
                case (#err(error)) { #err(error) };
                case (#done(view)) { #ok(view) };
                case (#execute(_)) { #err(#inProgress) };
              };
            };

            func markReleaseUnresolved(
              milestones : Types.MilestoneState,
              release : Types.MilestoneRelease,
              now : Int,
            ) {
              ignore milestones.releases.replace(
                release.milestoneId,
                { release with status = #unresolved; processing = false },
              );
              switch (milestones.milestones.get(release.milestoneId)) {
                case (?milestone) {
                  ignore milestones.milestones.replace(
                    release.milestoneId,
                    { milestone with status = #releaseUnresolved; updatedAt = now },
                  );
                };
                case null {};
              };
            };

            func markReleaseRejected(
              milestones : Types.MilestoneState,
              release : Types.MilestoneRelease,
              message : Text,
              now : Int,
            ) {
              ignore milestones.releases.replace(
                release.milestoneId,
                { release with status = #rejected(message); processing = false },
              );
              switch (milestones.milestones.get(release.milestoneId)) {
                case (?milestone) {
                  ignore milestones.milestones.replace(
                    release.milestoneId,
                    { milestone with status = #releaseRejected; updatedAt = now },
                  );
                };
                case null {};
              };
            };

            func releaseMemo(milestoneId : Nat) : Blob {
              Blob.fromArray([
                0x4D,
                0x49,
                0x4C,
                Nat8.fromNat((milestoneId / 1_677_721_6) % 256),
                Nat8.fromNat((milestoneId / 65_536) % 256),
                Nat8.fromNat((milestoneId / 256) % 256),
                Nat8.fromNat(milestoneId % 256),
              ]);
            };

            func validateText(value : Text, max : Nat, error : Types.MilestoneError) : Types.MilestoneOutcome {
              if (not isVisible(value) or value.size() > max) { #err(error) } else { #ok(()) };
            };

            func validateRemarks(remarks : ?Text) : Types.MilestoneOutcome {
              switch (remarks) {
                case null { #ok(()) };
                case (?value) {
                  if (value.size() > maxRemarks) { #err(#invalidEvidence) } else { #ok(()) };
                };
              };
            };

            func isVisible(value : Text) : Bool {
              for (character in value.toIter()) {
                if (character != ' ' and character != '\t' and character != '\n' and character != '\r') { return true };
              };
              false;
            };

            func checkedAdd(a : Nat, b : Nat) : ?Nat {
              let limit : Nat = 1_000_000_000_000_000;
              if (a > limit or b > limit) { null } else if (a + b > limit) { null } else { ?(a + b) };
            };

            func replaceMap(map : Map.Map<Nat, Nat>, key : Nat, value : Nat) {
              switch (map.get(key)) {
                case null { map.add(key, value) };
                case (?_) { ignore map.replace(key, value) };
              };
            };

            func addMap(map : Map.Map<Nat, Nat>, key : Nat, amount : Nat) {
              switch (map.get(key)) {
                case null { map.add(key, amount) };
                case (?existing) { ignore map.replace(key, existing + amount) };
              };
            };

            func subtractMap(map : Map.Map<Nat, Nat>, key : Nat, amount : Nat) {
              switch (map.get(key)) {
                case null {};
                case (?existing) {
                  if (existing >= amount) { ignore map.replace(key, existing - amount) };
                };
              };
            };

            func addIndex(map : Map.Map<Nat, List.List<Nat>>, key : Nat, id : Nat) {
              switch (map.get(key)) {
                case null {
                  let ids = List.empty<Nat>();
                  ids.add(id);
                  map.add(key, ids);
                };
                case (?ids) { ids.add(id) };
              };
            };

            func countByProposal(milestones : Types.MilestoneState, proposalId : Nat) : Nat {
              var count = 0;
              for (milestone in milestones.milestones.values()) {
                if (milestone.proposalId == proposalId and milestone.status != #deleted) { count += 1 };
              };
              count;
            };

            func hasSequence(milestones : Types.MilestoneState, proposalId : Nat, sequence : Nat) : Bool {
              for (milestone in milestones.milestones.values()) {
                if (milestone.proposalId == proposalId and milestone.status != #deleted and milestone.sequence == sequence) { return true };
              };
              false;
            };

            func hasSequenceOther(milestones : Types.MilestoneState, proposalId : Nat, sequence : Nat, milestoneId : Nat) : Bool {
              for (milestone in milestones.milestones.values()) {
                if (milestone.id != milestoneId and milestone.proposalId == proposalId and milestone.status != #deleted and milestone.sequence == sequence) { return true };
              };
              false;
            };

            type PlanStatus = { #valid; #invalid; #notFound };

            func proposalMilestoneStatus(milestones : Types.MilestoneState, proposalId : Nat) : PlanStatus {
              var found = false;
              for (milestone in milestones.milestones.values()) {
                if (milestone.proposalId == proposalId and milestone.status != #deleted) {
                  found := true;
                  if (milestone.status != #proposed) { return #invalid };
                };
              };
              if (not found) { #notFound } else { #valid };
            };

            func applyPlanDecision(
              milestones : Types.MilestoneState,
              proposalId : Nat,
              caller : Principal,
              now : Int,
              remarks : ?Text,
              outcome : { #approved; #rejected },
            ) {
              for (milestone in milestones.milestones.values()) {
                if (milestone.proposalId == proposalId and milestone.status != #deleted) {
                  let status = if (outcome == #approved) { #planApproved } else { #planRejected };
                  ignore milestones.milestones.replace(
                    milestone.id,
                    {
                      milestone with
                      status;
                      updatedAt = now;
                      planDecision = ?{
                        by = caller;
                        at = now;
                        outcome;
                        remarks;
                      };
                    },
                  );
                };
              };
            };

            func ownedNgoMilestone(
              directory : Types.DirectoryState,
              registry : Types.RegistryState,
              milestones : Types.MilestoneState,
              caller : Principal,
              milestoneId : Nat,
            ) : {
              #ok : (Types.Milestone, Types.Proposal);
              #err : Types.MilestoneError;
            } {
              if (caller.isAnonymous()) { #err(#anonymous) } else {
                switch (directory.users.get(caller)) {
                  case null { #err(#notNgo) };
                  case (?profile) {
                    if (profile.role != #ngo) { #err(#notNgo) } else {
                      switch (milestones.milestones.get(milestoneId)) {
                        case null { #err(#notFound) };
                        case (?milestone) {
                          switch (registry.proposals.get(milestone.proposalId)) {
                            case null { #err(#notFound) };
                            case (?proposal) {
                              if (proposal.owner != caller) { #err(#notOwner) } else { #ok(milestone, proposal) };
                            };
                          };
                        };
                      };
                    };
                  };
                };
              };
            };

            func corporateProposal(
              directory : Types.DirectoryState,
              registry : Types.RegistryState,
              caller : Principal,
              proposalId : Nat,
            ) : {
              #ok : (Types.Project, Types.Proposal);
              #err : Types.MilestoneError;
            } {
              if (caller.isAnonymous()) { #err(#anonymous) } else {
                switch (directory.users.get(caller)) {
                  case null { #err(#notCorporate) };
                  case (?profile) {
                    if (profile.role != #corporate) { #err(#notCorporate) } else {
                      switch (registry.proposals.get(proposalId)) {
                        case null { #err(#notFound) };
                        case (?proposal) {
                          switch (registry.projects.get(proposal.projectId)) {
                            case null { #err(#notFound) };
                            case (?project) {
                              if (project.creator != caller) { #err(#notOwner) } else { #ok(project, proposal) };
                            };
                          };
                        };
                      };
                    };
                  };
                };
              };
            };

  func corporateMilestone(
    directory : Types.DirectoryState,
    registry : Types.RegistryState,
    milestones : Types.MilestoneState,
    caller : Principal,
    milestoneId : Nat,
  ) : {
    #ok : (Types.Milestone, Types.Project);
    #err : Types.MilestoneError;
  } {
    if (caller.isAnonymous()) { #err(#anonymous) } else {
      switch (directory.users.get(caller)) {
        case null { #err(#notCorporate) };
        case (?profile) {
          if (profile.role != #corporate) { #err(#notCorporate) } else {
            switch (milestones.milestones.get(milestoneId)) {
              case null { #err(#notFound) };
              case (?milestone) {
                switch (registry.projects.get(milestone.projectId)) {
                  case null { #err(#notFound) };
                  case (?project) {
                    if (project.creator != caller) { #err(#notOwner) } else { #ok(milestone, project) };
                  };
                };
              };
            };
          };
        };
      };
    };
  };

  func page(
    milestones : Types.MilestoneState,
    nextId : Nat,
    cursor : ?Nat,
    limit : Nat,
    matches : Nat -> Bool,
  ) : Types.MilestonePageResult {
    if (limit == 0 or limit > 20) { #err(#invalidPage) } else {
      let start = switch (cursor) {
        case null { 1 };
        case (?cursorId) { if (cursorId >= nextId) { nextId } else { cursorId + 1 } };
      };
      let items = List.empty<Types.Milestone>();
      var id = start;
      var taken = 0;
      var last : ?Nat = null;
      while (id < nextId and taken < limit) {
        if (matches(id)) {
          switch (milestones.milestones.get(id)) {
            case (?milestone) {
              if (milestone.status != #deleted) {
                items.add(milestone);
                taken += 1;
                last := ?id;
              };
            };
            case null {};
          };
        };
        id += 1;
      };
      var more = false;
      while (id < nextId and not more) {
        if (matches(id)) {
          switch (milestones.milestones.get(id)) {
            case (?milestone) { if (milestone.status != #deleted) { more := true } };
            case null {};
          };
        };
        id += 1;
      };
      #ok({ items = items.toArray(); next = if (more) { last } else { null } });
    };
  };
};
