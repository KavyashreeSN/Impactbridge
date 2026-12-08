# ImpactBridge CSR — blockchain caniste

Motoko backend for the CSR platform. Phase 6 adds public, read-only project transaction history and funding summaries derived only from confirmed ICRC-2 deposits and confirmed ICRC-1 milestone releases. Phase 5 milestone accounting and Phase 4 deposit reconciliation remain unchanged. The React / Express / MongoDB application is unchanged.

Phase 1 liveness methods and Phase 2 registration remain in this canister.

## Data model

Timestamps are nanoseconds since the Unix epoch, the same clock as `Time.now()`.

### Project

| Field | Meaning |
| --- | --- |
| `id` | Stable number, assigned from 1 in creation order |
| `creator` | IC principal of the corporate that created it |
| `title`, `description`, `location` | Required text. Limits are 120, 2000, and 120 characters. Blank text is rejected |
| `category` | `education`, `environment`, `health`, or `community` |
| `fundingGoal` | Stored amount from 1 through 10^15. This is not a ledger balance |
| `start`, `end` | Schedule. `end` must be later than `start`, and the span cannot exceed 10 years of 365 days |
| `status` | `active` when created, then `completed` or `cancelled` |
| `createdAt`, `updatedAt` | Set when the project is created. `updatedAt` changes when a proposal is selected, or when the project is completed or cancelled |
| `completedAt` | Set only by completion |
| `cancelledAt` | Set only by cancellation |
| `approvedProposalId` | The one selected proposal, or null |

### Proposal

| Field | Meaning |
| --- | --- |
| `id` | Stable number, assigned from 1 in submission order |
| `projectId` | The project it answers |
| `owner` | IC principal of the NGO that submitted it. The canister uses the caller, not an owner argument |
| `requestedAmount` | Greater than 0 and no higher than that project's `fundingGoal` |
| `status` | `proposed`, then `approved` or `rejected` |
| `createdAt` | Set when the proposal is submitted |
| `decision` | Null until a decision. Then `{ by, at, outcome }` for the corporate owner and the decision time |

The duplicate check stores the pair `(projectId, caller principal)`. A second submission by that NGO to that project returns `duplicateProposal`, including after the first proposal was rejected.

## Authorization

The caller is the principal on the IC message. Anonymous callers are rejected on every project update.

| Action | Who |
| --- | --- |
| `createProject` | A registered corporate |
| `submitProposal` | A registered NGO, and only while the project is `active` |
| `approveProposal` | The corporate that created that project. The project must be `active`, the proposal must be `proposed`, and the project must not already have a selected proposal |
| `rejectProposal` | That same corporate, while the proposal is `proposed`. Rejection stays available after another proposal was selected |
| `completeProject` | The corporate creator, and only from `active` |
| `cancelProject` | The corporate creator or an admin, and only from `active` |
| Reads | Anyone, including anonymous |

An admin cannot approve, reject, or complete a project. Cancellation does not rewrite existing proposals. A later approval fails because the project is no longer `active`.

Approval writes `approvedProposalId` and the proposal decision. `fundingGoal` and `requestedAmount` stay as they were. Approval does not move ICP. A later deposit is a separate call.

A corporate may own at most 100 projects. A project may receive at most 100 proposals. An NGO may submit at most 100 proposals.

## Pagination

List methods take `cursor : ?Nat` and `limit : Nat`.

- `limit` must be from 1 through 20. Any other limit returns `invalidPage`.
- A null cursor starts at the lowest id.
- A cursor `C` returns matching records whose id is greater than `C`, in ascending id order. The record `C` is not returned again.
- `next` is the id of the last record on that page when another match exists. It is null when the page is exhausted.
- The following call passes `next` back as `cursor`.
- The same cursor returns the same page. Filtered lists use this same id order, so a record that does not match the filter is not counted as a skipped row.

`listProposalsByProject` returns `notFound` when the project id does not exist. The other lists return an empty page when nothing matches.

`listDepositsByProject` uses this same exclusive id cursor.

## Deposits

A project subaccount is 32 bytes: `C S R`, version `1`, twenty zero bytes, then the project id as eight big-endian bytes. A project id above 2^64-1 is rejected. The owner is this canister. The same project id always produces the same bytes.

`configureLedger` is controller-only. It can change the ledger until the first deposit intent. That intent stores the ledger principal, and later configuration is rejected. Retries, finalization, and reconciliation call the principal stored on the intent.

`deposit` is accepted only from the registered corporate who created the project, only while the project is `active`, and only after `approvedProposalId` is set. The idempotency key is one to 32 bytes and is scoped to that payer and project. The same key and amount resumes the same intent. The same key with a different amount returns `idempotencyConflict` and does not start a transfer.

Before the pull, the corporate approves this canister's default account for at least the deposit amount plus the transfer fee, with an `expires_at` in the future. The approval has its own fee. The canister reads the fee from the ledger, freezes it on the intent, and sends that fee on `icrc2_transfer_from`. Only the deposit amount is added to `depositedE8s`. The fee is not credited. `fundingGoal` remains the Phase 3 application number and is not an e8s cap.

A consensus `Ok` or `Duplicate` credits the block index once. `BadFee`, `InsufficientFunds`, `InsufficientAllowance`, `CreatedInFuture`, `BadBurn`, `GenericError`, and `TooOld` on the first transfer response reject the intent and credit nothing. A lost reply or `TemporarilyUnavailable` leaves the intent unresolved. `TooOld` on a later retry also stays unresolved. A credited intent is terminal. A rejected intent does not send another transfer; a new key is required.

`finalizeDeposit` may be called by the payer who still owns the project, or by a controller. If a call was abandoned with the processing flag set, finalization increments the attempt ticket and repeats the frozen arguments. A response for an older ticket cannot credit the deposit.

`reconcileDeposit` is controller-only and applies only to an unresolved intent that is not processing. The controller submits a block index. The canister reads that block with replicated ICRC-3 calls, including an archive callback when the ledger returns one. It credits the frozen amount only when the block is a `2xfer`, the spender is this canister's default account, and the payer, destination subaccount, amount, fee, memo, and `tx.ts` all match the intent. A `1xfer`, a missing spender, or any other gap leaves the intent unresolved. The recorded operator, block index, and timestamp are the controller, the credited index, and `Time.now()`.

An `icrc1_transfer` into the subaccount can increase the ledger balance and still leave `depositedE8s` unchanged. Cancellation does not return ICP.

## Methods

| Method | Kind | Result |
| --- | --- | --- |
| `health`, `getMetadata`, `getPingCount` | query | Phase 1 reads. Metadata reports phase `4` |
| `ping` | update | Phase 1 liveness counter |
| `getCaller`, `getMyProfile`, `getMyRole` | query | Phase 2 caller reads |
| `register`, `bootstrapAdmin`, `assignRole` | update | Phase 2 registration and roles |
| `createProject` | update | New project id, or a typed error |
| `submitProposal` | update | New proposal id, or a typed error |
| `approveProposal`, `rejectProposal` | update | Empty success, or a typed error |
| `completeProject`, `cancelProject` | update | Empty success, or a typed error |
| `getProject`, `getProposal` | query | The record, or null |
| `listProjects` | query | Page of every project |
| `listProjectsByCorporate` | query | Page filtered by a corporate principal |
| `listProposalsByProject` | query | Page for one project |
| `listProposalsByNgo` | query | Page for one NGO principal |
| `listApprovedProposals` | query | Page of proposals whose status is `approved` |
| `configureLedger` | update | Controller sets the local ledger before the first intent |
| `getDepositAccount` | query | Canister owner and project subaccount, or null |
| `getProjectEscrow` | query | Credited e8s and the project account, or null when the project is missing |
| `getDeposit` | query | One deposit intent, or null |
| `listDepositsByProject` | query | Exclusive-cursor page of deposits for one project |
| `deposit` | update | ICRC-2 pull into the project subaccount |
| `finalizeDeposit` | update | Resume a stuck intent with its frozen arguments |
| `reconcileDeposit` | update | Controller credits one unresolved intent from an ICRC-3 `2xfer` block |

Protected failures are typed variants. They are not traps.

## Phase 6 transaction transparency

Public reads derive transaction records only from confirmed ledger accounting:

- A deposit is successful only when `EscrowState.projectCredit` was credited by an ICRC-2 `Ok` or `Duplicate` response or by a verified ICRC-3 reconciliation.
- A release is successful only when the milestone release status is `released` and has a ledger block index.
- Pending, rejected, unresolved, and lost-release records are not exposed as successful transactions.
- Direct ICRC-1 transfers into a project subaccount do not create deposit transaction records.
- Ledger fees are exposed separately in the transaction `fee` field. The recipient release amount is not increased by the fee, and the fee is not counted again in `totalReleased`.

The project funding summary contains:

| Field | Meaning |
| --- | --- |
| `fundingGoal` | Original project funding goal |
| `totalVerifiedDeposits` | Sum of confirmed deposit amounts |
| `totalMilestoneAllocation` | Sum of all non-deleted milestone amounts |
| `totalReleased` | Sum of confirmed NGO release amounts, excluding fees |
| `remainingAvailableEscrow` | Verified escrow still held by the canister |
| `milestoneCount` | Number of non-deleted milestones |
| `completedMilestoneCount` | Milestones whose evidence was approved |
| `releasedMilestoneCount` | Milestones with confirmed release blocks |

Public Candid methods:

| Method | Arguments | Meaning |
| --- | --- | --- |
| `getProjectTransactionHistory` | `(projectId, cursor, limit, transactionType, transactionStatus)` | Newest-first confirmed transaction page; `limit` is 1–20 |
| `getTransactionDetails` | `(projectId, transactionId)` | One confirmed deposit or release record |
| `getProjectFundingSummary` | `(projectId)` | Project funding and milestone totals |
| `getMilestonePaymentStatus` | `(milestoneId)` | Milestone lifecycle plus optional release block and fee |
| `getOverallFundingStatistics` | `()` | Aggregate statistics across projects |

History filters use `opt TransactionType` and `opt TransactionStatus`. The implemented status value is `confirmed`; null includes confirmed transactions. Pagination uses an offset cursor: null starts at offset zero, and `next` is the next offset or null.

Example:

```text
getProjectTransactionHistory(1, null, 20, null, opt confirmed)
```

Example confirmed deposit:

```text
{
  id = { transactionType = deposit; sourceId = 3 };
  projectId = 1;
  transactionType = deposit;
  amount = 300000;
  fee = opt 10000;
  blockIndex = 601;
  timestamp = ...;
  principal = corporate-principal;
  status = confirmed;
}
```

Transaction IDs combine `transactionType` and the source deposit or milestone ID. Block indexes are stable ledger block references and are never counted twice within a project history.

## Toolchain

Run these commands in Ubuntu on WSL. The Motoko compiler has no Windows build.

| Tool | Version |
| --- | --- |
| Node.js | 22.23.5 at `~/.local/node-v22` |
| icp-cli | 1.8.0 |
| ic-wasm | 0.11.1 |
| mops | CLI 3.8.0 |
| moc | 2.2.4 |
| lintoko | 0.12.0 |
| mo:core | 2.7.0 |
| mo:test | 2.1.2, development dependency |
| pocket-ic | 16.1.0, used by `mops test` |
| Motoko recipe | `@dfinity/motoko@v5.1.0` |

`dfx` is not used.

## Layout

```text
blockchain/
├── icp.yaml
├── mops.toml
├── mops.lock
├── src/backend/
│   ├── main.mo
│   ├── types.mo
│   ├── backend.did
│   ├── lib/Foundation.mo
│   ├── lib/Auth.mo
│   ├── lib/ProposalSlot.mo
│   ├── lib/Projects.mo
│   ├── lib/DepositKey.mo
│   ├── lib/Subaccount.mo
│   ├── lib/Icrc3.mo
│   ├── lib/Escrow.mo
│   ├── mixins/Foundation.mo
│   ├── mixins/Auth.mo
│   ├── mixins/Projects.mo
│   ├── mixins/Escrow.mo
│   └── migrations/
│       ├── 20261121_152244.mo
│       ├── 20261121_164053.mo
│       ├── 20261121_173000.mo
│       └── 20261121_231000.mo
├── test/auth.test.mo
├── test/projects.test.mo
├── test/escrow.test.mo
├── test/milestones.test.mo
├── test/transparency.test.mo
├── icrc1_ledger_init.args
└── deployed/backend.most
```

Stable fields have no inline initializers. Each migration file is append-only. The Phase 4 migration copies the ping counter, directory, and registry, then adds an empty escrow. The Phase 5 migration preserves all Phase 1–4 fields and adds empty milestone and release state. The minting account in the local ledger init file is `csr-dev`. The funded account is `csr-corp`. Those principals are different.

## Local identities

These plaintext identities are for the local network only. Create them before starting the network. Keep each seed outside this repository, and do not use these identities on mainnet.

| Identity | Local principal | Role used locally |
| --- | --- | --- |
| `csr-dev` | `ds3lj-coyfo-ccfb4-2iqxb-g2zds-atdtg-uhh5f-vfqa5-i43hc-txnuh-3qe` | Controller and admin |
| `csr-corp` | `3hin7-ivd26-4xfrg-qpbg6-eswql-pmrif-c3duq-uo4zk-vwlhb-4zimo-rqe` | Corporate |
| `csr-member` | `e2lq2-vf6ro-hv77t-lshow-tkbjc-jc5on-wyeh3-klp5q-u2wpi-nukzk-aqe` | NGO |
| `csr-ngo` | `bsx3l-ijlr3-eoji7-emb5r-vxdiy-b65fx-kfz4u-xom6s-2oocf-fiyoz-3ae` | Second NGO |

## Run and test

From this directory inside Ubuntu:

```bash
mops check --fix
mops test
mops build backend
mops generate candid backend

icp network start -d
icp deploy --identity csr-dev
```

After an upgrade that changes stable state:

```bash
mops deployed backend
mops check --fix
icp network stop
```

`mops test` runs the Phase 2 authorization tests, Phase 3 project tests, Phase 4 deposit tests, Phase 5 milestone tests, and Phase 6 transaction transparency tests. Coverage includes verified transaction history, pending/failed exclusion, direct-transfer accounting, block deduplication, funding summaries, pagination and filters, migration stability, and all existing regressions. The latest automated run passed all 51 tests.

On 21 November 2026 the same canister was deployed locally as `backend` (`4caro-hl777-77775-aaaba-cai`). The network was a fresh install, so roles were registered again. Anonymous `createProject` returned `anonymous`. The NGO create returned `notCorporate`. The corporate create returned project `1`. The member proposal returned proposal `1`, and the same NGO's second submission returned `duplicateProposal`. The second NGO's proposal returned proposal `2`. Approving proposal `1` returned `ok`. Approving proposal `2` returned `proposalAlreadyApproved`. The admin approval returned `notOwner`.

`listProposalsByProject` with cursor `null` and limit `1` returned proposal `1` and `next = 1`. The following call with cursor `1` returned proposal `2` and `next = null`. `listProposalsByNgo` returned only the member's proposal. `listApprovedProposals` returned proposal `1`. Rejecting proposal `2` stored the corporate principal and the decision time. `ping` moved the counter to `1`.

A second `icp deploy --identity csr-dev` upgraded that canister. The ping count stayed `1`. The admin, corporate, and NGO roles were still present. Project `1` and rejected proposal `2` were unchanged, including `createdAt`, `updatedAt`, `approvedProposalId`, and the decision timestamp. `mops check --fix` passed against the new stable baseline.

## Limitations

- There is no browser sign-in in this repository. Local calls use CLI identities.
- Project, proposal, and deposit queries are public.
- `icp network stop` can leave a `pocket-ic` process listening on port 8000. If the next start says the address is in use, stop that process and start again.
- This phase does not withdraw ICP, release a milestone, or return funds when a project is cancelled.
- The mainnet ICP ledger principal `ryjl3-tyaaa-aaaaa-aaaba-cai` is public documentation only. Local tests use the separate ICRC ledger canister. Do not deploy this canister to mainnet with the plaintext `csr-dev` identity as a controller. A controller can upgrade the canister and a later upgrade could add a spend path. Before any real ICP, the controller set should be public, exclude anonymous, and be a hardware-backed identity or a governance canister. Review the wasm hash.
- The NNS ICP ledger does not expose ICRC-3 block reads. An unresolved deposit on that ledger cannot be reconciled by these rules and stays unresolved. The local ICRC ledger exposes `icrc3_get_blocks`, but the 2026-03-09 wasm returns `tx.op = "xfer"` and does not include `btype = "2xfer"`. Those blocks stay unresolved. A successful `icrc2_transfer_from` still credits through the ledger's `Ok` result.
- The React / Express / MongoDB application was not modified.
