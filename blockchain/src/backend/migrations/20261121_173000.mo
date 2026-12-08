// Adds the project registry. Copies the ping counter and the user directory.
import Map "mo:core/Map";
import Principal "mo:core/Principal";

module {
  type Profile = {
    displayName : Text;
    role : { #corporate; #ngo; #admin };
  };
  type Category = { #education; #environment; #health; #community };
  type ProjectStatus = { #active; #completed; #cancelled };
  type ProposalStatus = { #proposed; #approved; #rejected };
  type Decision = {
    by : Principal;
    at : Int;
    outcome : { #approved; #rejected };
  };
  type Project = {
    id : Nat;
    creator : Principal;
    title : Text;
    description : Text;
    location : Text;
    category : Category;
    fundingGoal : Nat;
    start : Int;
    end : Int;
    status : ProjectStatus;
    createdAt : Int;
    updatedAt : Int;
    completedAt : ?Int;
    cancelledAt : ?Int;
    approvedProposalId : ?Nat;
  };
  type Proposal = {
    id : Nat;
    projectId : Nat;
    owner : Principal;
    title : Text;
    description : Text;
    location : Text;
    category : Category;
    requestedAmount : Nat;
    start : Int;
    end : Int;
    status : ProposalStatus;
    createdAt : Int;
    decision : ?Decision;
  };
  type ProposalSlot = { projectId : Nat; owner : Principal };

  type OldActor = {
    foundation : { var pingCount : Nat };
    directory : {
      var users : Map.Map<Principal, Profile>;
      var bootstrapped : Bool;
    };
  };
  type NewActor = {
    foundation : { var pingCount : Nat };
    directory : {
      var users : Map.Map<Principal, Profile>;
      var bootstrapped : Bool;
    };
    registry : {
      var projects : Map.Map<Nat, Project>;
      var proposals : Map.Map<Nat, Proposal>;
      var proposalByProjectOwner : Map.Map<ProposalSlot, Nat>;
      var nextProjectId : Nat;
      var nextProposalId : Nat;
    };
  };

  public func migration(old : OldActor) : NewActor {
    {
      foundation = { var pingCount = old.foundation.pingCount };
      directory = {
        var users = old.directory.users;
        var bootstrapped = old.directory.bootstrapped;
      };
      registry = {
        var projects = Map.empty();
        var proposals = Map.empty();
        var proposalByProjectOwner = Map.empty();
        var nextProjectId = 1;
        var nextProposalId = 1;
      };
    };
  };
};
