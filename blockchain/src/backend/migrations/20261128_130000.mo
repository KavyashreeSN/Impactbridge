import List "mo:core/List";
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
  type DepositKey = { payer : Principal; projectId : Nat; memo : Blob };
  type DepositRejection = {
    #badFee : { expectedFee : Nat };
    #insufficientFunds : { balance : Nat };
    #insufficientAllowance : { allowance : Nat };
    #createdInFuture : { ledgerTime : Nat64 };
    #tooOld;
    #badBurn : { minBurn : Nat };
    #generic : { code : Nat; message : Text };
    #allowanceExpired;
    #allowanceMissingExpiry;
  };
  type DepositStatus = {
    #prepared;
    #unresolved;
    #credited : Nat;
    #rejected : DepositRejection;
  };
  type Deposit = {
    id : Nat;
    projectId : Nat;
    payer : Principal;
    amount : Nat;
    fee : ?Nat;
    memo : Blob;
    createdAtTime : Nat64;
    ledger : Principal;
    status : DepositStatus;
    processing : Bool;
    attempt : Nat;
    transferSends : Nat;
    reconciledBy : ?Principal;
    reconciledBlock : ?Nat;
    reconciledAt : ?Int;
  };

  type OldActor = {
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
    escrow : {
      var ledger : ?Principal;
      var hasIntent : Bool;
      var deposits : Map.Map<Nat, Deposit>;
      var nextDepositId : Nat;
      var idempotency : Map.Map<DepositKey, Nat>;
      var blockCredit : Map.Map<Nat, Nat>;
      var projectCredit : Map.Map<Nat, Nat>;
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
    escrow : {
      var ledger : ?Principal;
      var hasIntent : Bool;
      var deposits : Map.Map<Nat, Deposit>;
      var nextDepositId : Nat;
      var idempotency : Map.Map<DepositKey, Nat>;
      var blockCredit : Map.Map<Nat, Nat>;
      var projectCredit : Map.Map<Nat, Nat>;
    };
    milestones : {
      var milestones : Map.Map<Nat, {
        id : Nat;
        projectId : Nat;
        proposalId : Nat;
        sequence : Nat;
        title : Text;
        description : Text;
        amount : Nat;
        status : {
          #deleted;
          #proposed;
          #planApproved;
          #planRejected;
          #evidenceSubmitted;
          #evidenceRejected;
          #completed;
          #releasePending;
          #releaseUnresolved;
          #releaseRejected;
          #released;
        };
        createdAt : Int;
        updatedAt : Int;
        planDecision : ?{
          by : Principal;
          at : Int;
          outcome : { #approved; #rejected };
          remarks : ?Text;
        };
        evidence : ?{
          references : [Text];
          details : ?Text;
          submittedBy : Principal;
          submittedAt : Int;
        };
        evidenceDecision : ?{
          by : Principal;
          at : Int;
          outcome : { #approved; #rejected };
          remarks : ?Text;
        };
      }>;
      var milestonesByProject : Map.Map<Nat, List.List<Nat>>;
      var milestonesByProposal : Map.Map<Nat, List.List<Nat>>;
      var allocatedByProject : Map.Map<Nat, Nat>;
      var allocatedByProposal : Map.Map<Nat, Nat>;
      var releasedByProject : Map.Map<Nat, Nat>;
      var releasedGrossByProject : Map.Map<Nat, Nat>;
      var nextMilestoneId : Nat;
      var releases : Map.Map<Nat, {
        milestoneId : Nat;
        projectId : Nat;
        destination : Principal;
        amount : Nat;
        fee : ?Nat;
        memo : Blob;
        createdAtTime : Nat64;
        ledger : Principal;
        status : {
          #prepared;
          #pending;
          #unresolved;
          #rejected : Text;
          #released : Nat;
        };
        processing : Bool;
        attempt : Nat;
        transferSends : Nat;
        blockIndex : ?Nat;
        initiatedBy : Principal;
        initiatedAt : Int;
        settledAt : ?Int;
      }>;
      var releaseBlock : Map.Map<Nat, Nat>;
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
        var projects = old.registry.projects;
        var proposals = old.registry.proposals;
        var proposalByProjectOwner = old.registry.proposalByProjectOwner;
        var nextProjectId = old.registry.nextProjectId;
        var nextProposalId = old.registry.nextProposalId;
      };
      escrow = {
        var ledger = old.escrow.ledger;
        var hasIntent = old.escrow.hasIntent;
        var deposits = old.escrow.deposits;
        var nextDepositId = old.escrow.nextDepositId;
        var idempotency = old.escrow.idempotency;
        var blockCredit = old.escrow.blockCredit;
        var projectCredit = old.escrow.projectCredit;
      };
      milestones = {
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
  };
};
