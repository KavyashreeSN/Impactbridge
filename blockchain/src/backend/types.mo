import Map "mo:core/Map";
import Principal "mo:core/Principal";
import Result "mo:core/Result";
import List "mo:core/List";
import ProposalSlot "lib/ProposalSlot";
import DepositKeyLib "lib/DepositKey";

module {
  // Stable counter used to prove update calls persist on the replica.
  public type FoundationState = {
    var pingCount : Nat;
  };

  public type Health = {
    status : Text;
    phase : Nat;
    service : Text;
  };

  public type Metadata = {
    service : Text;
    phase : Nat;
    description : Text;
  };

  // Admin is privileged. Callers may request only the two self-service roles.
  public type Role = {
    #corporate;
    #ngo;
    #admin;
  };

  public type RegistrantRole = {
    #corporate;
    #ngo;
  };

  public type Profile = {
    displayName : Text;
    role : Role;
  };

  // Returned to the caller. The principal is the IC caller, not a stored copy of a user argument.
  public type ProfileView = {
    principal : Principal;
    displayName : Text;
    role : Role;
  };

  public type AuthError = {
    #anonymous;
    #invalidDisplayName;
    #alreadyRegistered;
    #notAdmin;
    #notController;
    #adminAlreadyBootstrapped;
    #unknownUser;
    #lastAdmin;
  };

  public type Outcome = Result.Result<(), AuthError>;

  public type DirectoryState = {
    var users : Map.Map<Principal, Profile>;
    var bootstrapped : Bool;
  };

  // Categories match the CSR application. A variant rejects unknown values.
  public type Category = {
    #education;
    #environment;
    #health;
    #community;
  };

  public type ProjectStatus = {
    #active;
    #completed;
    #cancelled;
  };

  public type ProposalStatus = {
    #proposed;
    #approved;
    #rejected;
  };

  // The corporate's selection. `at` is nanoseconds since the Unix epoch.
  // Approval is not an ICP transfer, escrow deposit, or fund release.
  public type Decision = {
    by : Principal;
    at : Int;
    outcome : { #approved; #rejected };
  };

  public type Project = {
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

  public type Proposal = {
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

  public type ProjectInput = {
    title : Text;
    description : Text;
    location : Text;
    category : Category;
    fundingGoal : Nat;
    start : Int;
    end : Int;
  };

  public type ProposalInput = {
    title : Text;
    description : Text;
    location : Text;
    category : Category;
    requestedAmount : Nat;
    start : Int;
    end : Int;
  };

  // `next` is an exclusive id cursor. Null means there is no further match.
  public type ProjectPage = {
    items : [Project];
    next : ?Nat;
  };

  public type ProposalPage = {
    items : [Proposal];
    next : ?Nat;
  };

  public type ProjectError = {
    #anonymous;
    #notCorporate;
    #notNgo;
    #notOwner;
    #notFound;
    #invalidTitle;
    #invalidDescription;
    #invalidLocation;
    #invalidAmount;
    #invalidDuration;
    #invalidTransition;
    #projectNotOpen;
    #duplicateProposal;
    #proposalAlreadyApproved;
    #limitReached;
    #invalidPage;
  };

  public type ProjectIdResult = Result.Result<Nat, ProjectError>;
  public type ProjectOutcome = Result.Result<(), ProjectError>;
  public type ProjectPageResult = Result.Result<ProjectPage, ProjectError>;
  public type ProposalPageResult = Result.Result<ProposalPage, ProjectError>;

  public type RegistryState = {
    var projects : Map.Map<Nat, Project>;
    var proposals : Map.Map<Nat, Proposal>;
    // One entry per NGO caller and project. The value is the proposal id.
    var proposalByProjectOwner : Map.Map<ProposalSlot.Slot, Nat>;
    var nextProjectId : Nat;
    var nextProposalId : Nat;
  };

  // One idempotency key belongs to one payer and one project.
  public type DepositKey = DepositKeyLib.Key;

  public type DepositRejection = {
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

  public type DepositStatus = {
    #prepared;
    #unresolved;
    #credited : Nat;
    #rejected : DepositRejection;
  };

  public type Deposit = {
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

  public type DepositError = {
    #anonymous;
    #notCorporate;
    #notOwner;
    #notFound;
    #projectNotOpen;
    #proposalNotApproved;
    #invalidAmount;
    #invalidIdempotencyKey;
    #invalidProjectId;
    #ledgerNotConfigured;
    #ledgerLocked;
    #notController;
    #idempotencyConflict;
    #inProgress;
    #unresolved;
    #badFee : { expectedFee : Nat };
    #insufficientFunds : { balance : Nat };
    #insufficientAllowance : { allowance : Nat };
    #createdInFuture : { ledgerTime : Nat64 };
    #temporarilyUnavailable;
    #ledgerError : { code : Nat; message : Text };
    #tooOld;
    #badBurn : { minBurn : Nat };
    #allowanceExpired;
    #allowanceMissingExpiry;
    #invalidPage;
    #rejected;
  };

  public type DepositView = {
    depositId : Nat;
    blockIndex : Nat;
  };

  public type DepositResult = Result.Result<DepositView, DepositError>;

  public type DepositPage = {
    items : [Deposit];
    next : ?Nat;
  };

  public type DepositPageResult = Result.Result<DepositPage, DepositError>;

  public type EscrowAccount = {
    owner : Principal;
    subaccount : ?Blob;
  };

  public type ProjectEscrow = {
    depositedE8s : Nat;
    account : EscrowAccount;
  };

  public type EscrowState = {
    var ledger : ?Principal;
    var hasIntent : Bool;
    var deposits : Map.Map<Nat, Deposit>;
    var nextDepositId : Nat;
    var idempotency : Map.Map<DepositKey, Nat>;
    var blockCredit : Map.Map<Nat, Nat>;
    var projectCredit : Map.Map<Nat, Nat>;
  };

  public type MilestoneStatus = {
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

  public type MilestonePlanDecision = {
    by : Principal;
    at : Int;
    outcome : { #approved; #rejected };
    remarks : ?Text;
  };

  public type MilestoneEvidence = {
    references : [Text];
    details : ?Text;
    submittedBy : Principal;
    submittedAt : Int;
  };

  public type EvidenceDecision = {
    by : Principal;
    at : Int;
    outcome : { #approved; #rejected };
    remarks : ?Text;
  };

  public type Milestone = {
    id : Nat;
    projectId : Nat;
    proposalId : Nat;
    sequence : Nat;
    title : Text;
    description : Text;
    amount : Nat;
    status : MilestoneStatus;
    createdAt : Int;
    updatedAt : Int;
    planDecision : ?MilestonePlanDecision;
    evidence : ?MilestoneEvidence;
    evidenceDecision : ?EvidenceDecision;
  };

  public type MilestoneReleaseStatus = {
    #prepared;
    #pending;
    #unresolved;
    #rejected : Text;
    #released : Nat;
  };

  public type MilestoneRelease = {
    milestoneId : Nat;
    projectId : Nat;
    destination : Principal;
    amount : Nat;
    fee : ?Nat;
    memo : Blob;
    createdAtTime : Nat64;
    ledger : Principal;
    status : MilestoneReleaseStatus;
    processing : Bool;
    attempt : Nat;
    transferSends : Nat;
    blockIndex : ?Nat;
    initiatedBy : Principal;
    initiatedAt : Int;
    settledAt : ?Int;
  };

  public type MilestoneState = {
    var milestones : Map.Map<Nat, Milestone>;
    var milestonesByProject : Map.Map<Nat, List.List<Nat>>;
    var milestonesByProposal : Map.Map<Nat, List.List<Nat>>;
    var allocatedByProject : Map.Map<Nat, Nat>;
    var allocatedByProposal : Map.Map<Nat, Nat>;
    var releasedByProject : Map.Map<Nat, Nat>;
    var releasedGrossByProject : Map.Map<Nat, Nat>;
    var nextMilestoneId : Nat;
    var releases : Map.Map<Nat, MilestoneRelease>;
    var releaseBlock : Map.Map<Nat, Nat>;
  };

  public type MilestoneError = {
    #anonymous;
    #notNgo;
    #notCorporate;
    #notOwner;
    #notFound;
    #invalidTitle;
    #invalidDescription;
    #invalidAmount;
    #invalidSequence;
    #duplicateSequence;
    #invalidEvidence;
    #invalidTransition;
    #projectNotOpen;
    #proposalNotApproved;
    #allocationExceeded;
    #escrowExceeded;
    #invalidPage;
    #limitReached;
    #ledgerNotConfigured;
    #ledgerError : { code : Nat; message : Text };
    #temporarilyUnavailable;
    #insufficientEscrow : { balance : Nat };
    #badFee : { expectedFee : Nat };
    #inProgress;
    #unresolved;
    #duplicateBlock;
  };

  public type MilestoneIdResult = Result.Result<Nat, MilestoneError>;
  public type MilestoneOutcome = Result.Result<(), MilestoneError>;
  public type MilestonePage = {
    items : [Milestone];
    next : ?Nat;
  };
  public type MilestonePageResult = Result.Result<MilestonePage, MilestoneError>;
  public type MilestoneReleaseView = {
    milestoneId : Nat;
    blockIndex : Nat;
  };
  public type MilestoneReleaseResult = Result.Result<MilestoneReleaseView, MilestoneError>;

  public type TransactionType = {
    #deposit;
    #release;
  };

  public type TransactionStatus = {
    #confirmed;
  };

  public type TransactionId = {
    transactionType : TransactionType;
    sourceId : Nat;
  };

  public type ProjectTransaction = {
    id : TransactionId;
    projectId : Nat;
    transactionType : TransactionType;
    milestoneId : ?Nat;
    amount : Nat;
    fee : ?Nat;
    blockIndex : Nat;
    timestamp : Int;
    principal : Principal;
    status : TransactionStatus;
  };

  public type ProjectFundingStatus = {
    #unfunded;
    #partiallyFunded;
    #fullyAllocated;
    #completed;
  };

  public type ProjectFundingSummary = {
    projectId : Nat;
    fundingGoal : Nat;
    totalVerifiedDeposits : Nat;
    totalEscrowBalance : Nat;
    totalMilestoneAllocation : Nat;
    totalReleased : Nat;
    remainingAvailableEscrow : Nat;
    pendingMilestoneAllocations : Nat;
    fundingStatus : ProjectFundingStatus;
    milestoneCount : Nat;
    completedMilestoneCount : Nat;
    releasedMilestoneCount : Nat;
  };

  public type MilestoneReleasePaymentStatus = {
    #notReleased;
    #released : Nat;
  };

  public type MilestonePaymentStatus = {
    milestoneId : Nat;
    projectId : Nat;
    status : MilestoneStatus;
    amount : Nat;
    allocatedAmount : Nat;
    evidenceSubmitted : Bool;
    evidenceApproved : Bool;
    releaseStatus : MilestoneReleasePaymentStatus;
    releaseTransactionId : ?TransactionId;
    blockIndex : ?Nat;
    fee : ?Nat;
    settledAt : ?Int;
  };

  public type OverallFundingStatistics = {
    projectCount : Nat;
    totalFundingGoal : Nat;
    totalVerifiedDeposits : Nat;
    totalEscrowBalance : Nat;
    totalMilestoneAllocation : Nat;
    totalReleased : Nat;
    remainingAvailableEscrow : Nat;
    pendingMilestoneAllocations : Nat;
    projectSummaries : [ProjectFundingSummary];
    milestonePaymentCount : Nat;
    releasedMilestoneCount : Nat;
  };

  public type AuditEventType = {
    #deposit;
    #milestoneCreation;
    #milestoneAllocation;
    #evidenceSubmission;
    #milestoneApproval;
    #fundRelease;
    #projectFundingChange;
  };

  public type AuditRecord = {
    id : Nat;
    eventType : AuditEventType;
    projectId : Nat;
    milestoneId : ?Nat;
    principal : Principal;
    timestamp : Int;
    transactionReference : ?TransactionId;
    details : Text;
  };

  public type AuditPage = {
    items : [AuditRecord];
    next : ?Nat;
  };

  public type AuditPageResult = Result.Result<AuditPage, TransactionError>;

  public type TransactionError = {
    #notFound;
    #invalidPage;
  };

  public type TransactionPage = {
    items : [ProjectTransaction];
    next : ?Nat;
  };

  public type TransactionPageResult = Result.Result<TransactionPage, TransactionError>;
  public type ProjectTransactionResult = Result.Result<ProjectTransaction, TransactionError>;
};
