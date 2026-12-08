# ImpactBridge Manual Testing – Phases 1–6

Run all commands in Ubuntu/WSL from `ImpactBridge/blockchain`.

```bash
cd /mnt/c/Users/Kavyashravya/OneDrive/Attachments/ImpactBridge/blockchain
```

## 1. Start the local environment

```bash
icp network start -d
icp network status
icp deploy
icp canister status backend
icp canister status icrc1_ledger
```

Expected: the replica is running, both canisters are installed, and no command reports a mainnet or network error.
Failure: stop and run `icp network stop`, then `icp network start -d`.

Use identities:

```bash
icp identity list
icp identity use csr-dev
```

If identities do not exist:

```bash
icp identity new csr-dev
icp identity new csr-corp
icp identity new csr-member
icp identity new csr-ngo
```

Do not use these identities on mainnet.

## 2. Admin bootstrap and role verification

Switch to `csr-dev`.

```bash
icp identity use csr-dev
icp canister call backend bootstrapAdmin '("Local Admin")'
icp canister call backend getMyProfile
```

Success: `bootstrapAdmin` returns `variant { ok }`, and `getMyProfile` reports role `admin`.
Failure: `adminAlreadyBootstrapped` means an admin is already registered.

Register an NGO or corporate only through the role-specific self-registration:

```bash
icp canister call backend register '("Corporate", variant { corporate })'
icp canister call backend register '("NGO", variant { ngo })'
```

## 3. Corporate registration

```bash
icp identity use csr-corp
icp canister call backend register '("Acme CSR", variant { corporate })'
icp canister call backend getMyProfile
```

Success: profile role is `corporate`.

Negative test:

```bash
icp canister call backend register '("Duplicate", variant { corporate })'
```

Expected: `alreadyRegistered`.

## 4. NGO registration

```bash
icp identity use csr-member
icp canister call backend register '("River NGO", variant { ngo })'
icp canister call backend getMyProfile
```

Success: profile role is `ngo`.

## 5. Corporate creates a project

Remain as `csr-corp`.

```bash
icp canister call backend createProject '("School Kits", "Books for classrooms", "Pune", variant { education }, 500000, 1, 2000000000)'
```

Success: `variant { ok = 1 }` or another positive project ID.
Failure:

- Anonymous: `anonymous`
- NGO caller: `notCorporate`
- Blank title or invalid duration: `invalidTitle` or `invalidDuration`

Record the project ID.

## 6. NGO submits a proposal

Switch to `csr-member`.

```bash
icp canister call backend submitProposal '(1, "Kit delivery", "Deliver books", "Pune", variant { education }, 400000, 1, 2000000000)'
```

Success: approved project ID is shown as `ok = proposalId`.
Failure:

- Corporate caller: `notNgo`
- Duplicate proposal by the same NGO: `duplicateProposal`
- Amount above the project goal: `invalidAmount`

## 7. Proposal approval and rejection

Switch to `csr-corp`.

```bash
icp canister call backend approveProposal '(1)'
```

Success: `variant { ok }`.

Negative tests:

```bash
icp identity use csr-member
icp canister call backend approveProposal '(1)'
```

Expected: `notOwner`.

```bash
icp identity use csr-dev
icp canister call backend approveProposal '(1)'
```

Expected: `notOwner`; admin cannot bypass corporate approval.

To test rejection, create another project and proposal, then use the corporate:

```bash
icp identity use csr-corp
icp canister call backend rejectProposal '(proposalId)'
```

Success: `ok`. The proposal status becomes `rejected`.

## 8. Configure and verify the ledger

Switch to `csr-dev`.

```bash
icp canister id icrc1_ledger
icp canister call backend configureLedger '(principal "LEDGER-CANISTER-ID")'
```

Success: `variant { ok }`.
Failure:

- Non-controller: `notController`
- Second configuration after an intent exists: `ledgerLocked`

## 9. ICRC-2 project funding

The corporate must create an allowance with the ledger. First inspect the project escrow account:

```bash
icp identity use csr-corp
icp canister call backend getDepositAccount '(1)'
```

Create a ledger approval and deposit using the ledger's ICRC-2 interface. Consult the generated ledger Candid for exact argument names:

```bash
icp canister call icrc1_ledger icrc2_approve '(record { amount = 410000; spender = record { owner = principal "BACKEND-CANISTER-ID"; subaccount = null }; expires_at = opt 2000000000000000000 })'
icp canister call backend deposit '(1, 300000, blob "deposit-1")'
```

Success:

- The deposit call returns `ok = record { depositId = ...; blockIndex = ... }`.
- `getProjectEscrow(1)` reports verified e8s.

Negative tests:

- Deposit before proposal approval: `proposalNotApproved`
- NGO or another corporate payer: `notCorporate` or `notOwner`
- Zero amount: `invalidAmount`
- Reuse the same key with a different amount: `idempotencyConflict`
- Insufficient allowance or funds: typed allowance/funds errors

Direct ICRC-1 deposit test:

Transfer directly to `getDepositAccount(1)` and call `getProjectEscrow(1)`. The actual subaccount balance may increase, but the verified `depositedE8s` must not increase until the existing reconciliation flow confirms an ICRC-2/ICRC-3 deposit.

## 10. Milestone creation

Switch to `csr-member`.

```bash
icp canister call backend createMilestone '(1, "Deliver first shipment", "Deliver 100 book kits", 100000, 1)'
icp canister call backend createMilestone '(1, "Deliver final shipment", "Deliver remaining kits", 150000, 2)'
icp canister call backend getMilestone '(milestoneId)'
icp canister call backend listMilestonesByProposal '(1, null, 20)'
```

Success: both calls return positive milestone IDs.

Negative tests:

- Corporate caller: `notNgo`
- Another NGO: `notOwner`
- Zero or oversized amount: `invalidAmount`
- Duplicate sequence: `duplicateSequence`
- Sequence zero: `invalidSequence`
- Allocation above proposal amount or verified escrow: `allocationExceeded` or `escrowExceeded`

## 11. Milestone plan approval

Switch to `csr-corp`.

```bash
icp canister call backend approveMilestonePlan '(1, opt "Approved")'
icp canister call backend getMilestone '(1)'
```

Success: milestone status is `planApproved`.

Negative tests:

- NGO caller: `notCorporate`
- Another corporate: `notOwner`
- Admin caller: `notCorporate`

## 12. Evidence submission and resubmission

Switch to `csr-member`.

```bash
icp canister call backend submitMilestoneEvidence '(1, vec { "https://example.local/shipment-proof.pdf"; "sha256:abc123" }, opt "Delivered to the school")'
```

Success: milestone status is `evidenceSubmitted`.

Before plan approval, submission must return `invalidTransition`.

## 13. Evidence approval and rejection

Corporate:

```bash
icp identity use csr-corp
icp canister call backend approveMilestoneEvidence '(1, opt "Verified")'
```

Success: status becomes `completed`.

To test rejection:

```bash
icp canister call backend rejectMilestoneEvidence '(1, opt "Insufficient documentation")'
```

Success: status becomes `evidenceRejected`.

NGO resubmission:

```bash
icp identity use csr-member
icp canister call backend submitMilestoneEvidence '(1, vec { "https://example.local/new-proof.pdf" }, opt "Additional evidence")'
```

Success: status returns to `evidenceSubmitted`.

## 14. Milestone fund release

After evidence approval:

```bash
icp identity use csr-corp
icp canister call backend releaseMilestone '(1)'
```

Success: `ok = record { milestoneId = 1; blockIndex = ledgerBlock }`.

Negative tests:

- Release before evidence approval: `invalidTransition`
- NGO caller: `notCorporate`
- Another corporate: `notOwner`
- Releasing the same milestone again: `done` with the existing block, or a terminal released response
- Insufficient escrow: `insufficientEscrow`

Retry an unresolved release:

```bash
icp canister call backend retryMilestoneRelease '(1)'
```

Success: the retry uses the frozen ledger, amount, fee, destination, and timestamp.

## 15. Project transaction history

Anyone can read without registration:

```bash
icp canister call backend getProjectTransactionHistory '(1, null, 20, null, opt variant { confirmed })'
icp canister call backend getProjectTransactionHistory '(1, null, 20, opt variant { deposit }, null)'
icp canister call backend getProjectTransactionHistory '(1, null, 20, opt variant { release }, null)'
```

Success:

- Confirmed deposits and releases appear.
- Each result has a ledger block index.
- Failed, pending, unresolved, and direct ICRC-1 entries do not appear.

Invalid tests:

```bash
icp canister call backend getProjectTransactionHistory '(1, null, 0, null, null)'
icp canister call backend getProjectTransactionHistory '(1, opt 999999, 20, null, null)'
```

Expected: `invalidPage`.

## 16. Transaction details

Use the transaction ID returned in history:

```bash
icp canister call backend getTransactionDetails '(1, record { transactionType = variant { deposit }; sourceId = 1 })'
icp canister call backend getTransactionDetails '(1, record { transactionType = variant { release }; sourceId = 1 })'
```

Success: details include project ID, amount, block index, timestamp, payer/recipient, fee, and confirmed status.

## 17. Funding summary

```bash
icp canister call backend getProjectFundingSummary '(1)'
```

Verify:

- Funding goal matches project.
- Verified deposits equal confirmed ICRC-2/ICRC-3 credits.
- Milestone allocation equals non-deleted milestone amounts.
- Released amount equals confirmed release amounts only.
- Remaining escrow is consistent with active allocations and confirmed ledger debits.
- Milestone counts match milestone records.

## 18. Milestone payment status

```bash
icp canister call backend getMilestonePaymentStatus '(1)'
```

Before release: status is `completed`, with null block.
After release: status is `released`, with the ledger block and frozen fee.

## 19. Overall funding statistics

```bash
icp canister call backend getOverallFundingStatistics
```

Success: totals across all projects match summed confirmed funding records.

## 20. Verification checklist

For every phase:

- Pending and failed transactions are absent from history.
- A duplicate deposit key never credits twice.
- A duplicate release block never pays twice.
- Admin cannot create, approve, evidence-review or release on behalf of the corporate.
- Another NGO or corporate cannot modify records it does not own.
- Invalid pagination is rejected.
- All public query calls work anonymously.
- `mops check`, `mops test`, Candid generation, and stable compatibility pass.
