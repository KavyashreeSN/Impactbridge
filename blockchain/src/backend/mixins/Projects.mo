import Time "mo:core/Time";
import Principal "mo:core/Principal";
import ProjectsLib "../lib/Projects";
import Types "../types";

// Project API. `registry` is owned by the actor.
// The caller is the principal on the IC message.
//
// Pagination uses an exclusive id cursor. Pass null to start at the lowest id.
// Each page returns `next`, the id of its last record, only when another match
// exists. The next call passes that id back as `cursor`, and that id is not
// returned again. Limits are 1 through 20. Pages are ordered by ascending id.
mixin (directory : Types.DirectoryState, registry : Types.RegistryState) {
  public shared ({ caller }) func createProject(
    title : Text,
    description : Text,
    location : Text,
    category : Types.Category,
    fundingGoal : Nat,
    start : Int,
    end : Int,
  ) : async Types.ProjectIdResult {
    ProjectsLib.createProject(
      directory,
      registry,
      caller,
      { title; description; location; category; fundingGoal; start; end },
      Time.now(),
    );
  };

  public shared ({ caller }) func submitProposal(
    projectId : Nat,
    title : Text,
    description : Text,
    location : Text,
    category : Types.Category,
    requestedAmount : Nat,
    start : Int,
    end : Int,
  ) : async Types.ProjectIdResult {
    ProjectsLib.submitProposal(
      directory,
      registry,
      caller,
      projectId,
      { title; description; location; category; requestedAmount; start; end },
      Time.now(),
    );
  };

  // Records the corporate owner's selection. It does not transfer ICP.
  public shared ({ caller }) func approveProposal(proposalId : Nat) : async Types.ProjectOutcome {
    ProjectsLib.approveProposal(registry, caller, proposalId, Time.now());
  };

  public shared ({ caller }) func rejectProposal(proposalId : Nat) : async Types.ProjectOutcome {
    ProjectsLib.rejectProposal(registry, caller, proposalId, Time.now());
  };

  public shared ({ caller }) func completeProject(projectId : Nat) : async Types.ProjectOutcome {
    ProjectsLib.completeProject(registry, caller, projectId, Time.now());
  };

  public shared ({ caller }) func cancelProject(projectId : Nat) : async Types.ProjectOutcome {
    ProjectsLib.cancelProject(directory, registry, caller, projectId, Time.now());
  };

  public query func getProject(id : Nat) : async ?Types.Project {
    ProjectsLib.getProject(registry, id);
  };

  public query func getProposal(id : Nat) : async ?Types.Proposal {
    ProjectsLib.getProposal(registry, id);
  };

  public query func listProjects(cursor : ?Nat, limit : Nat) : async Types.ProjectPageResult {
    ProjectsLib.listProjects(registry, cursor, limit);
  };

  public query func listProjectsByCorporate(
    corporate : Principal,
    cursor : ?Nat,
    limit : Nat,
  ) : async Types.ProjectPageResult {
    ProjectsLib.listProjectsByCorporate(registry, corporate, cursor, limit);
  };

  public query func listProposalsByProject(
    projectId : Nat,
    cursor : ?Nat,
    limit : Nat,
  ) : async Types.ProposalPageResult {
    ProjectsLib.listProposalsByProject(registry, projectId, cursor, limit);
  };

  public query func listProposalsByNgo(
    ngo : Principal,
    cursor : ?Nat,
    limit : Nat,
  ) : async Types.ProposalPageResult {
    ProjectsLib.listProposalsByNgo(registry, ngo, cursor, limit);
  };

  public query func listApprovedProposals(cursor : ?Nat, limit : Nat) : async Types.ProposalPageResult {
    ProjectsLib.listApprovedProposals(registry, cursor, limit);
  };
};
