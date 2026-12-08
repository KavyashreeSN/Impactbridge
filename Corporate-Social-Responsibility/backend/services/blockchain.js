const { Actor, HttpAgent, AnonymousIdentity } = require('@dfinity/agent');
const { IDL } = require('@dfinity/candid');
const { Principal } = require('@dfinity/principal');
const { Ed25519KeyIdentity } = require('@dfinity/identity');

function natVariant(name) {
  return IDL.Variant({ [name]: IDL.Null });
}

const TransactionType = IDL.Variant({ deposit: IDL.Null, release: IDL.Null });
const TransactionStatus = IDL.Variant({ confirmed: IDL.Null });
const TransactionId = IDL.Record({ transactionType: TransactionType, sourceId: IDL.Nat });
const ProjectTransaction = IDL.Record({
  id: TransactionId,
  projectId: IDL.Nat,
  transactionType: TransactionType,
  milestoneId: IDL.Opt(IDL.Nat),
  amount: IDL.Nat,
  fee: IDL.Opt(IDL.Nat),
  blockIndex: IDL.Nat,
  timestamp: IDL.Int,
  principal: IDL.Principal,
  status: TransactionStatus,
});

const FundingStatus = IDL.Variant({
  unfunded: IDL.Null,
  partiallyFunded: IDL.Null,
  fullyAllocated: IDL.Null,
  completed: IDL.Null,
});

const FundingSummary = IDL.Record({
  projectId: IDL.Nat,
  fundingGoal: IDL.Nat,
  totalVerifiedDeposits: IDL.Nat,
  totalEscrowBalance: IDL.Nat,
  totalMilestoneAllocation: IDL.Nat,
  totalReleased: IDL.Nat,
  remainingAvailableEscrow: IDL.Nat,
  pendingMilestoneAllocations: IDL.Nat,
  fundingStatus: FundingStatus,
  milestoneCount: IDL.Nat,
  completedMilestoneCount: IDL.Nat,
  releasedMilestoneCount: IDL.Nat,
});

const MilestoneStatus = IDL.Variant({
  deleted: IDL.Null,
  proposed: IDL.Null,
  planApproved: IDL.Null,
  planRejected: IDL.Null,
  evidenceSubmitted: IDL.Null,
  evidenceRejected: IDL.Null,
  completed: IDL.Null,
  releasePending: IDL.Null,
  releaseUnresolved: IDL.Null,
  releaseRejected: IDL.Null,
  released: IDL.Null,
});

const MilestonePaymentStatus = IDL.Record({
  milestoneId: IDL.Nat,
  projectId: IDL.Nat,
  status: MilestoneStatus,
  amount: IDL.Nat,
  allocatedAmount: IDL.Nat,
  evidenceSubmitted: IDL.Bool,
  evidenceApproved: IDL.Bool,
  releaseStatus: IDL.Variant({ notReleased: IDL.Null, released: IDL.Nat }),
  releaseTransactionId: IDL.Opt(TransactionId),
  blockIndex: IDL.Opt(IDL.Nat),
  fee: IDL.Opt(IDL.Nat),
  settledAt: IDL.Opt(IDL.Int),
});

const OverallStatistics = IDL.Record({
  projectCount: IDL.Nat,
  totalFundingGoal: IDL.Nat,
  totalVerifiedDeposits: IDL.Nat,
  totalEscrowBalance: IDL.Nat,
  totalMilestoneAllocation: IDL.Nat,
  totalReleased: IDL.Nat,
  remainingAvailableEscrow: IDL.Nat,
  pendingMilestoneAllocations: IDL.Nat,
  projectSummaries: IDL.Vec(FundingSummary),
  milestonePaymentCount: IDL.Nat,
  releasedMilestoneCount: IDL.Nat,
});

const Category = IDL.Variant({
  education: IDL.Null,
  environment: IDL.Null,
  health: IDL.Null,
  community: IDL.Null,
});

const ProjectStatus = IDL.Variant({
  active: IDL.Null,
  completed: IDL.Null,
  cancelled: IDL.Null,
});

const Project = IDL.Record({
  id: IDL.Nat,
  creator: IDL.Principal,
  title: IDL.Text,
  description: IDL.Text,
  location: IDL.Text,
  category: Category,
  fundingGoal: IDL.Nat,
  start: IDL.Int,
  end: IDL.Int,
  status: ProjectStatus,
  createdAt: IDL.Int,
  updatedAt: IDL.Int,
  completedAt: IDL.Opt(IDL.Int),
  cancelledAt: IDL.Opt(IDL.Int),
  approvedProposalId: IDL.Opt(IDL.Nat),
});

const Decision = IDL.Record({
  at: IDL.Int,
  by: IDL.Principal,
  outcome: IDL.Variant({ approved: IDL.Null, rejected: IDL.Null }),
});

const ProposalStatus = IDL.Variant({
  proposed: IDL.Null,
  approved: IDL.Null,
  rejected: IDL.Null,
});

const Proposal = IDL.Record({
  id: IDL.Nat,
  projectId: IDL.Nat,
  owner: IDL.Principal,
  title: IDL.Text,
  description: IDL.Text,
  location: IDL.Text,
  category: Category,
  requestedAmount: IDL.Nat,
  start: IDL.Int,
  end: IDL.Int,
  status: ProposalStatus,
  createdAt: IDL.Int,
  decision: IDL.Opt(Decision),
});

const PageError = IDL.Variant({
  notFound: IDL.Null,
  invalidPage: IDL.Null,
  anonymous: IDL.Null,
  notCorporate: IDL.Null,
  notNgo: IDL.Null,
  notOwner: IDL.Null,
  projectNotOpen: IDL.Null,
  proposalAlreadyApproved: IDL.Null,
  duplicateProposal: IDL.Null,
  invalidTitle: IDL.Null,
  invalidDescription: IDL.Null,
  invalidLocation: IDL.Null,
  invalidAmount: IDL.Null,
  invalidDuration: IDL.Null,
  invalidTransition: IDL.Null,
  limitReached: IDL.Null,
});

const Milestone = IDL.Record({
  id: IDL.Nat,
  projectId: IDL.Nat,
  proposalId: IDL.Nat,
  title: IDL.Text,
  description: IDL.Text,
  amount: IDL.Nat,
  sequence: IDL.Nat,
  status: MilestoneStatus,
  evidence: IDL.Opt(IDL.Record({
    submittedBy: IDL.Principal,
    submittedAt: IDL.Int,
    references: IDL.Vec(IDL.Text),
    details: IDL.Opt(IDL.Text),
  })),
  evidenceDecision: IDL.Opt(IDL.Record({
    by: IDL.Principal,
    at: IDL.Int,
    outcome: IDL.Variant({ approved: IDL.Null, rejected: IDL.Null }),
    remarks: IDL.Opt(IDL.Text),
  })),
  planDecision: IDL.Opt(IDL.Record({
    by: IDL.Principal,
    at: IDL.Int,
    outcome: IDL.Variant({ approved: IDL.Null, rejected: IDL.Null }),
    remarks: IDL.Opt(IDL.Text),
  })),
  createdAt: IDL.Int,
  updatedAt: IDL.Int,
});

const AuditEventType = IDL.Variant({
  deposit: IDL.Null,
  milestoneCreation: IDL.Null,
  milestoneAllocation: IDL.Null,
  evidenceSubmission: IDL.Null,
  milestoneApproval: IDL.Null,
  fundRelease: IDL.Null,
  projectFundingChange: IDL.Null,
});

const AuditRecord = IDL.Record({
  id: IDL.Nat,
  eventType: AuditEventType,
  projectId: IDL.Nat,
  milestoneId: IDL.Opt(IDL.Nat),
  principal: IDL.Principal,
  timestamp: IDL.Int,
  transactionReference: IDL.Opt(TransactionId),
  details: IDL.Text,
});

function idlFactory({ IDL: I = IDL }) {
  return I.Service({
    getCaller: I.Func([], [I.Principal], ['query']),
    getMyProfile: I.Func([], [I.Opt(I.Record({
      principal: I.Principal,
      displayName: I.Text,
      role: I.Variant({ admin: I.Null, corporate: I.Null, ngo: I.Null }),
    }))], ['query']),
    getMyRole: I.Func([], [I.Opt(I.Variant({ admin: I.Null, corporate: I.Null, ngo: I.Null }))], ['query']),
    register: I.Func(
      [I.Text, I.Variant({ corporate: I.Null, ngo: I.Null })],
      [I.Variant({ ok: I.Null, err: I.Variant({
        anonymous: I.Null, invalidDisplayName: I.Null, alreadyRegistered: I.Null,
      }) })],
    ),
    getProject: I.Func([I.Nat], [I.Opt(Project)], ['query']),
    getProposal: I.Func([I.Nat], [I.Opt(Proposal)], ['query']),
    createProject: I.Func(
      [I.Text, I.Text, I.Text, Category, I.Nat, I.Int, I.Int],
      [I.Variant({ ok: I.Nat, err: PageError })],
    ),
    submitProposal: I.Func(
      [I.Nat, I.Text, I.Text, I.Text, Category, I.Nat, I.Int, I.Int],
      [I.Variant({ ok: I.Nat, err: PageError })],
    ),
    approveProposal: I.Func([I.Nat], [I.Variant({ ok: I.Null, err: PageError })]),
    rejectProposal: I.Func([I.Nat], [I.Variant({ ok: I.Null, err: PageError })]),
    createMilestone: I.Func(
      [I.Nat, I.Text, I.Text, I.Nat, I.Nat],
      [I.Variant({ ok: I.Nat, err: I.Variant({
        anonymous: I.Null, notNgo: I.Null, notCorporate: I.Null, notOwner: I.Null,
        notFound: I.Null, invalidAmount: I.Null, invalidTitle: I.Null,
        invalidDescription: I.Null, invalidSequence: I.Null,
        duplicateSequence: I.Null, allocationExceeded: I.Null,
        projectNotOpen: I.Null, proposalNotApproved: I.Null, limitReached: I.Null,
      }) })],
    ),
    submitMilestoneEvidence: I.Func(
      [I.Nat, I.Vec(I.Text), I.Opt(I.Text)],
      [I.Variant({ ok: I.Null, err: I.Variant({
        anonymous: I.Null, notNgo: I.Null, notOwner: I.Null, notFound: I.Null,
        invalidEvidence: I.Null, invalidTransition: I.Null,
      }) })],
    ),
    approveMilestoneEvidence: I.Func(
      [I.Nat, I.Opt(I.Text)],
      [I.Variant({ ok: I.Null, err: I.Variant({
        anonymous: I.Null, notCorporate: I.Null, notOwner: I.Null, notFound: I.Null,
        invalidTransition: I.Null,
      }) })],
    ),
    rejectMilestoneEvidence: I.Func(
      [I.Nat, I.Opt(I.Text)],
      [I.Variant({ ok: I.Null, err: I.Variant({
        anonymous: I.Null, notCorporate: I.Null, notOwner: I.Null, notFound: I.Null,
        invalidTransition: I.Null,
      }) })],
    ),
    getMilestone: I.Func([I.Nat], [I.Opt(Milestone)], ['query']),
    listMilestonesByProject: I.Func(
      [I.Nat, I.Opt(I.Nat), I.Nat],
      [I.Variant({
        ok: I.Record({ items: I.Vec(Milestone), next: I.Opt(I.Nat) }),
        err: I.Variant({ notFound: I.Null, invalidPage: I.Null }),
      })],
      ['query'],
    ),
    getProjectTransactionHistory: I.Func(
      [I.Nat, I.Opt(I.Nat), I.Nat, I.Opt(TransactionType), I.Opt(TransactionStatus)],
      [I.Variant({
        ok: I.Record({ items: I.Vec(ProjectTransaction), next: I.Opt(I.Nat) }),
        err: I.Variant({ notFound: I.Null, invalidPage: I.Null }),
      })],
      ['query'],
    ),
    getTransactionDetails: I.Func(
      [I.Nat, TransactionId],
      [I.Variant({
        ok: ProjectTransaction,
        err: I.Variant({ notFound: I.Null, invalidPage: I.Null }),
      })],
      ['query'],
    ),
    getProjectFundingSummary: I.Func([I.Nat], [I.Opt(FundingSummary)], ['query']),
    getMilestonePaymentStatus: I.Func([I.Nat], [I.Opt(MilestonePaymentStatus)], ['query']),
    getOverallFundingStatistics: I.Func([], [OverallStatistics], ['query']),
    getAuditRecords: I.Func(
      [I.Opt(I.Nat), I.Opt(I.Nat), I.Nat],
      [I.Variant({
        ok: I.Record({ items: I.Vec(AuditRecord), next: I.Opt(I.Nat) }),
        err: I.Variant({ notFound: I.Null, invalidPage: I.Null }),
      })],
      ['query'],
    ),
    deposit: I.Func(
      [I.Nat, I.Nat, I.Vec(I.Nat8)],
      [I.Variant({
        ok: I.Record({ depositId: I.Nat, blockIndex: I.Nat }),
        err: I.Variant({
          anonymous: I.Null, notCorporate: I.Null, notOwner: I.Null, notFound: I.Null,
          projectNotOpen: I.Null, proposalNotApproved: I.Null, invalidAmount: I.Null,
          invalidIdempotencyKey: I.Null, invalidProjectId: I.Null, ledgerNotConfigured: I.Null,
          ledgerLocked: I.Null, notController: I.Null, idempotencyConflict: I.Null,
          inProgress: I.Null, unresolved: I.Null, temporarilyUnavailable: I.Null,
          tooOld: I.Null, allowanceExpired: I.Null, allowanceMissingExpiry: I.Null,
          rejected: I.Null, invalidPage: I.Null,
        }),
      })],
    ),
    releaseMilestone: I.Func(
      [I.Nat],
      [I.Variant({
        ok: I.Record({ milestoneId: I.Nat, blockIndex: I.Nat }),
        err: I.Variant({
          anonymous: I.Null, notNgo: I.Null, notCorporate: I.Null, notOwner: I.Null,
          notFound: I.Null, invalidAmount: I.Null, invalidTransition: I.Null,
          projectNotOpen: I.Null, proposalNotApproved: I.Null, allocationExceeded: I.Null,
          escrowExceeded: I.Null, invalidPage: I.Null, limitReached: I.Null,
          ledgerNotConfigured: I.Null, temporarilyUnavailable: I.Null, insufficientEscrow: I.Record({ balance: I.Nat }),
          badFee: I.Record({ expectedFee: I.Nat }), inProgress: I.Null,
          unresolved: I.Null, duplicateBlock: I.Null,
        }),
      })],
    ),
  });
}

class BlockchainService {
  constructor() {
    this.host = process.env.ICP_HOST || 'http://127.0.0.1:8000';
    this.canisterId = process.env.BACKEND_CANISTER_ID;
  }

  async actor(useIdentity = false) {
    if (!this.canisterId) throw new Error('BACKEND_CANISTER_ID is not configured');
    let identity = new AnonymousIdentity();
    const secretKeyHex = process.env.ICP_PRIVATE_KEY_HEX;
    if (useIdentity && secretKeyHex) {
      const bytes = Uint8Array.from(Buffer.from(secretKeyHex, 'hex'));
      identity = Ed25519KeyIdentity.fromSecretKey(bytes);
    } else if (useIdentity) {
      throw new Error('ICP_PRIVATE_KEY_HEX is required for blockchain updates');
    }
    const agent = await HttpAgent.create({ host: this.host, identity });
    if (process.env.ICP_DFX_NETWORK === 'local') {
      await agent.fetchRootKey();
    }
    return Actor.createActor(idlFactory, { agent, canisterId: this.canisterId });
  }

  serializeVariantVariant(value) {
    if (!value) return null;
    return value;
  }
}

module.exports = new BlockchainService();
