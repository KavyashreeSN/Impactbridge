import Blob "mo:core/Blob";
import Map "mo:core/Map";
import Nat "mo:core/Nat";
import Nat8 "mo:core/Nat8";
import Principal "mo:core/Principal";
import { test; suite } "mo:test";
import Prim "mo:⛔";
import Escrow "../src/backend/lib/Escrow";
import Milestones "../src/backend/lib/Milestones";
import Projects "../src/backend/lib/Projects";
import Transparency "../src/backend/lib/Transparency";
import Types "../src/backend/types";

func principalNumber(number : Nat) : Principal {
  Prim.principalOfBlob(
    Blob.fromArray([Nat8.fromNat(number / 256), Nat8.fromNat(number % 256), 1])
  );
};

let corporate = Principal.fromText("aaaaa-aa");
let ngo = Principal.fromText("un4fu-tqaaa-aaaab-qadjq-cai");
let admin = principalNumber(21);
let ledger = principalNumber(40);
let createdAt : Int = 1_700_000_000_000_000_000;
let day : Int = 86_400_000_000_000;

func directory() : Types.DirectoryState {
  let result : Types.DirectoryState = { var users = Map.empty(); var bootstrapped = true };
  result.users.add(corporate, { displayName = "Acme"; role = #corporate });
  result.users.add(ngo, { displayName = "River"; role = #ngo });
  result.users.add(admin, { displayName = "Admin"; role = #admin });
  result;
};

func registry() : Types.RegistryState {
  {
    var projects = Map.empty();
    var proposals = Map.empty();
    var proposalByProjectOwner = Map.empty();
    var nextProjectId = 1;
    var nextProposalId = 1;
  };
};

func setup() : (Types.DirectoryState, Types.RegistryState, Types.EscrowState, Types.MilestoneState, Nat, Nat) {
  let directoryState = directory();
  let registryState = registry();
  let escrow = Escrow.empty();
  let milestones = Milestones.empty();
  switch (Escrow.configureLedger(escrow, admin, true, ledger)) {
    case (#ok) {};
    case (#err(_)) { assert false };
  };
  let projectId = switch (Projects.createProject(
    directoryState,
    registryState,
    corporate,
    {
      title = "Transparent project";
      description = "Public transaction reporting";
      location = "Pune";
      category = #education;
      fundingGoal = 500_000;
      start = createdAt;
      end = createdAt + day;
    },
    createdAt,
  )) {
    case (#ok(id)) { id };
    case (#err(_)) { assert false; 0 };
  };
  let proposalId = switch (Projects.submitProposal(
    directoryState,
    registryState,
    ngo,
    projectId,
    {
      title = "Transparent delivery";
      description = "Deliver funded work";
      location = "Pune";
      category = #education;
      requestedAmount = 400_000;
      start = createdAt;
      end = createdAt + day;
    },
    createdAt,
  )) {
    case (#ok(id)) { id };
    case (#err(_)) { assert false; 0 };
  };
  switch (Projects.approveProposal(registryState, corporate, proposalId, createdAt)) {
    case (#ok) {};
    case (#err(_)) { assert false };
  };
  (directoryState, registryState, escrow, milestones, projectId, proposalId);
};

func creditDeposit(
  directoryState : Types.DirectoryState,
  registryState : Types.RegistryState,
  escrow : Types.EscrowState,
  projectId : Nat,
  amount : Nat,
  memoByte : Nat8,
  blockIndex : Nat,
) {
  let started = switch (Escrow.beginDeposit(directoryState, registryState, escrow, corporate, projectId, amount, Blob.fromArray([memoByte]), createdAt)) {
    case (#execute(value)) { value };
    case (_) { assert false; { depositId = 0; ticket = 0 } };
  };
  switch (Escrow.freezeFee(escrow, started.depositId, started.ticket, 10_000)) {
    case (#ok(_)) {};
    case (#stale(_)) { assert false };
  };
  assert Escrow.noteTransferSend(escrow, started.depositId, started.ticket);
  switch (Escrow.applyTransfer(escrow, started.depositId, started.ticket, #Ok(blockIndex))) {
    case (#ok(view)) { assert view.blockIndex == blockIndex };
    case (_) { assert false };
  };
};

suite("project transaction transparency", func() {
  test("verified deposits appear and pending deposits do not", func() {
    let (directoryState, registryState, escrow, milestones, projectId, _) = setup();
    let pending = switch (Escrow.beginDeposit(directoryState, registryState, escrow, corporate, projectId, 50_000, Blob.fromArray([1]), createdAt)) {
      case (#execute(value)) { value };
      case (_) { assert false; { depositId = 0; ticket = 0 } };
    };
    switch (Transparency.transactionPage(escrow, milestones, projectId, null, 20, null, null)) {
      case (#ok(page)) { assert page.items.size() == 0 };
      case (_) { assert false };
    };
    switch (Escrow.freezeFee(escrow, pending.depositId, pending.ticket, 10_000)) {
      case (#ok(_)) {};
      case (#stale(_)) { assert false };
    };
    assert Escrow.noteTransferSend(escrow, pending.depositId, pending.ticket);
    switch (Escrow.applyTransfer(escrow, pending.depositId, pending.ticket, #Ok(501))) {
      case (#ok(_)) {};
      case (_) { assert false };
    };
    switch (Transparency.transactionPage(escrow, milestones, projectId, null, 20, ?#deposit, ?#confirmed)) {
      case (#ok(page)) {
        assert page.items.size() == 1;
        assert page.items[0].amount == 50_000;
        assert page.items[0].blockIndex == 501;
        assert page.items[0].principal == corporate;
      };
      case (_) { assert false };
    };
  });

  test("direct ICRC-1 balance does not create a verified deposit transaction", func() {
    let (_, _, escrow, milestones, projectId, _) = setup();
    switch (Transparency.transactionPage(escrow, milestones, projectId, null, 20, ?#deposit, null)) {
      case (#ok(page)) { assert page.items.size() == 0 };
      case (_) { assert false };
    };
  });

  test("successful release appears with block and fee without changing transaction amount", func() {
    let (directoryState, registryState, escrow, milestones, projectId, proposalId) = setup();
    creditDeposit(directoryState, registryState, escrow, projectId, 300_000, 1, 601);
    let milestoneId = switch (Milestones.create(directoryState, registryState, escrow, milestones, ngo, proposalId, "Books", "Delivery", 100_000, 1, createdAt)) {
      case (#ok(id)) { id };
      case (_) { assert false; 0 };
    };
    switch (Milestones.approvePlan(directoryState, registryState, milestones, corporate, proposalId, null, createdAt)) {
      case (#ok) {};
      case (_) { assert false };
    };
    switch (Milestones.submitEvidence(directoryState, registryState, milestones, ngo, milestoneId, ["hash"], null, createdAt)) {
      case (#ok) {};
      case (_) { assert false };
    };
    switch (Milestones.decideEvidence(directoryState, registryState, milestones, corporate, milestoneId, true, null, createdAt)) {
      case (#ok) {};
      case (_) { assert false };
    };
    let started = switch (Milestones.beginRelease(directoryState, registryState, escrow, milestones, corporate, milestoneId, createdAt)) {
      case (#execute(value)) { value };
      case (_) { assert false; { milestoneId = 0; ticket = 0 } };
    };
    ignore Milestones.freezeFee(milestones, milestoneId, started.ticket, 10_000);
    assert Milestones.noteTransferSend(milestones, milestoneId, started.ticket);
    switch (Milestones.applyTransfer(escrow, milestones, milestoneId, started.ticket, #Ok(602), createdAt + 1)) {
      case (#ok(_)) {};
      case (_) { assert false };
    };
    switch (Transparency.transactionDetails(escrow, milestones, projectId, { transactionType = #release; sourceId = milestoneId })) {
      case (#ok(transaction)) {
        assert transaction.amount == 100_000;
        assert transaction.blockIndex == 602;
        assert transaction.principal == ngo;
        assert transaction.fee == ?10_000;
      };
      case (_) { assert false };
    };
  });

  test("failed release and unresolved release are excluded from successful payments", func() {
    let (directoryState, registryState, escrow, milestones, projectId, proposalId) = setup();
    creditDeposit(directoryState, registryState, escrow, projectId, 300_000, 2, 701);
    let milestoneId = switch (Milestones.create(directoryState, registryState, escrow, milestones, ngo, proposalId, "Books", "Delivery", 100_000, 1, createdAt)) {
      case (#ok(id)) { id };
      case (_) { assert false; 0 };
    };
    switch (Milestones.approvePlan(directoryState, registryState, milestones, corporate, proposalId, null, createdAt)) {
      case (#ok) {};
      case (_) { assert false };
    };
    switch (Milestones.submitEvidence(directoryState, registryState, milestones, ngo, milestoneId, ["hash"], null, createdAt)) {
      case (#ok) {};
      case (_) { assert false };
    };
    switch (Milestones.decideEvidence(directoryState, registryState, milestones, corporate, milestoneId, true, null, createdAt)) {
      case (#ok) {};
      case (_) { assert false };
    };
    let started = switch (Milestones.beginRelease(directoryState, registryState, escrow, milestones, corporate, milestoneId, createdAt)) {
      case (#execute(value)) { value };
      case (_) { assert false; { milestoneId = 0; ticket = 0 } };
    };
    ignore Milestones.freezeFee(milestones, milestoneId, started.ticket, 10_000);
    assert Milestones.noteTransferSend(milestones, milestoneId, started.ticket);
    switch (Milestones.noteCallLost(milestones, milestoneId, started.ticket)) {
      case (#err(#unresolved)) {};
      case (_) { assert false };
    };
    switch (Transparency.transactionPage(escrow, milestones, projectId, null, 20, ?#release, null)) {
      case (#ok(page)) { assert page.items.size() == 0 };
      case (_) { assert false };
    };
  });

  test("funding summary and pagination filters are accurate", func() {
    let (directoryState, registryState, escrow, milestones, projectId, proposalId) = setup();
    creditDeposit(directoryState, registryState, escrow, projectId, 300_000, 3, 801);
    let first = switch (Milestones.create(directoryState, registryState, escrow, milestones, ngo, proposalId, "One", "First", 100_000, 1, createdAt)) {
      case (#ok(id)) { id };
      case (_) { assert false; 0 };
    };
    let second = switch (Milestones.create(directoryState, registryState, escrow, milestones, ngo, proposalId, "Two", "Second", 150_000, 2, createdAt)) {
      case (#ok(id)) { id };
      case (_) { assert false; 0 };
    };
    switch (Milestones.approvePlan(directoryState, registryState, milestones, corporate, proposalId, null, createdAt)) {
      case (#ok) {};
      case (_) { assert false };
    };
    for (id in [first, second].vals()) {
      ignore Milestones.submitEvidence(directoryState, registryState, milestones, ngo, id, ["hash"], null, createdAt);
      ignore Milestones.decideEvidence(directoryState, registryState, milestones, corporate, id, true, null, createdAt);
    };
    let started = switch (Milestones.beginRelease(directoryState, registryState, escrow, milestones, corporate, first, createdAt)) {
      case (#execute(value)) { value };
      case (_) { assert false; { milestoneId = 0; ticket = 0 } };
    };
    ignore Milestones.freezeFee(milestones, first, started.ticket, 10_000);
    ignore Milestones.noteTransferSend(milestones, first, started.ticket);
    ignore Milestones.applyTransfer(escrow, milestones, first, started.ticket, #Ok(802), createdAt + 1);

    switch (Transparency.fundingSummary(registryState, escrow, milestones, projectId)) {
      case (?summary) {
        assert summary.fundingGoal == 500_000;
        assert summary.totalVerifiedDeposits == 300_000;
        assert summary.totalMilestoneAllocation == 250_000;
        assert summary.totalReleased == 100_000;
        assert summary.remainingAvailableEscrow == 40_000;
        assert summary.milestoneCount == 2;
        assert summary.completedMilestoneCount == 2;
        assert summary.releasedMilestoneCount == 1;
      };
      case null { assert false };
    };
    switch (Transparency.transactionPage(escrow, milestones, projectId, null, 1, null, null)) {
      case (#ok(page)) {
        assert page.items.size() == 1;
        assert page.next == ?1;
      };
      case (_) { assert false };
    };
    switch (Transparency.transactionPage(escrow, milestones, projectId, ?1, 1, ?#release, null)) {
      case (#ok(page)) { assert page.items.size() == 0 };
      case (_) { assert false };
    };
    switch (Transparency.transactionPage(escrow, milestones, projectId, ?999, 1, null, null)) {
      case (#err(#invalidPage)) {};
      case (_) { assert false };
    };
  });

  test("milestone payment status and overall statistics are derived from confirmed records", func() {
    let (directoryState, registryState, escrow, milestones, projectId, proposalId) = setup();
    creditDeposit(directoryState, registryState, escrow, projectId, 200_000, 4, 901);
    let milestoneId = switch (Milestones.create(directoryState, registryState, escrow, milestones, ngo, proposalId, "Test", "Delivery", 80_000, 1, createdAt)) {
      case (#ok(id)) { id };
      case (_) { assert false; 0 };
    };
    switch (Milestones.approvePlan(directoryState, registryState, milestones, corporate, proposalId, null, createdAt)) {
      case (#ok) {};
      case (_) { assert false };
    };
    switch (Milestones.submitEvidence(directoryState, registryState, milestones, ngo, milestoneId, ["hash"], null, createdAt)) {
      case (#ok) {};
      case (_) { assert false };
    };
    switch (Milestones.decideEvidence(directoryState, registryState, milestones, corporate, milestoneId, true, null, createdAt)) {
      case (#ok) {};
      case (_) { assert false };
    };
    switch (Transparency.milestonePaymentStatus(milestones, milestoneId)) {
      case (?status) {
        assert status.status == #completed;
        assert status.amount == 80_000;
        assert status.blockIndex == null;
      };
      case null { assert false };
    };
    let statistics = Transparency.overallStatistics(registryState, escrow, milestones);
    assert statistics.projectCount == 1;
    assert statistics.totalFundingGoal == 500_000;
    assert statistics.totalVerifiedDeposits == 200_000;
    assert statistics.totalMilestoneAllocation == 80_000;
    assert statistics.totalReleased == 0;
    assert statistics.remainingAvailableEscrow == 120_000;
  });

  test("audit records are derived from immutable confirmed state", func() {
    let (directoryState, registryState, escrow, milestones, projectId, _) = setup();
    creditDeposit(directoryState, registryState, escrow, projectId, 100_000, 5, 1001);
    switch (Transparency.auditPage(registryState, escrow, milestones, ?projectId, null, 20)) {
      case (#ok(page)) {
        assert page.items.size() >= 2;
        var foundDeposit = false;
        var foundFundingChange = false;
        for (record in page.items.vals()) {
          if (record.eventType == #deposit) { foundDeposit := true };
          if (record.eventType == #projectFundingChange) { foundFundingChange := true };
        };
        assert foundDeposit;
        assert foundFundingChange;
      };
      case (_) { assert false };
    };
  });
});
