import Blob "mo:core/Blob";
import Map "mo:core/Map";
import Nat "mo:core/Nat";
import Nat8 "mo:core/Nat8";
import Principal "mo:core/Principal";
import { test; suite } "mo:test";
import Prim "mo:⛔";
import Escrow "../src/backend/lib/Escrow";
import Milestones "../src/backend/lib/Milestones";
import Migration "../src/backend/migrations/20261128_130000";
import Projects "../src/backend/lib/Projects";
import Types "../src/backend/types";

func principalNumber(number : Nat) : Principal {
  Prim.principalOfBlob(
    Blob.fromArray([Nat8.fromNat(number / 256), Nat8.fromNat(number % 256), 1])
  );
};

let corporate = Principal.fromText("aaaaa-aa");
let otherCorporate = Principal.fromText("ryjl3-tyaaa-aaaaa-aaaba-cai");
let ngo = Principal.fromText("un4fu-tqaaa-aaaab-qadjq-cai");
let otherNgo = principalNumber(20);
let admin = principalNumber(21);
let ledger = principalNumber(40);
let createdAt : Int = 1_700_000_000_000_000_000;
let day : Int = 86_400_000_000_000;

func directoryWith(entries : [(Principal, Text, Types.Role)]) : Types.DirectoryState {
  let directory : Types.DirectoryState = { var users = Map.empty(); var bootstrapped = true };
  for ((principal, name, role) in entries.vals()) {
    directory.users.add(principal, { displayName = name; role });
  };
  directory;
};

func standardDirectory() : Types.DirectoryState {
  directoryWith([
    (corporate, "Acme", #corporate),
    (otherCorporate, "Northwind", #corporate),
    (ngo, "River", #ngo),
    (otherNgo, "Harbor", #ngo),
    (admin, "Admin", #admin),
  ]);
};

func emptyRegistry() : Types.RegistryState {
  {
    var projects = Map.empty();
    var proposals = Map.empty();
    var proposalByProjectOwner = Map.empty();
    var nextProjectId = 1;
    var nextProposalId = 1;
  };
};

func setup() : (Types.DirectoryState, Types.RegistryState, Types.EscrowState, Types.MilestoneState, Nat, Nat) {
  let directory = standardDirectory();
  let registry = emptyRegistry();
  let escrow = Escrow.empty();
  let milestones = Milestones.empty();
  switch (Escrow.configureLedger(escrow, admin, true, ledger)) {
    case (#ok) {};
    case (#err(_)) { assert false };
  };
  let projectId = switch (Projects.createProject(
    directory,
    registry,
    corporate,
    {
      title = "School kits";
      description = "Books for one classroom";
      location = "Pune";
      category = #education;
      fundingGoal = 1_000_000;
      start = createdAt;
      end = createdAt + day;
    },
    createdAt,
  )) {
    case (#ok(id)) { id };
    case (#err(_)) { assert false; 0 };
  };
  let proposalId = switch (Projects.submitProposal(
    directory,
    registry,
    ngo,
    projectId,
    {
      title = "Kit delivery";
      description = "Deliver books";
      location = "Pune";
      category = #education;
      requestedAmount = 500_000;
      start = createdAt;
      end = createdAt + day;
    },
    createdAt,
  )) {
    case (#ok(id)) { id };
    case (#err(_)) { assert false; 0 };
  };
  switch (Projects.approveProposal(registry, corporate, proposalId, createdAt)) {
    case (#ok) {};
    case (#err(_)) { assert false };
  };
  switch (escrow.projectCredit.get(projectId)) {
    case null { escrow.projectCredit.add(projectId, 500_000) };
    case (?_) { assert false };
  };
  (directory, registry, escrow, milestones, projectId, proposalId);
};

func createMilestone(
  directory : Types.DirectoryState,
  registry : Types.RegistryState,
  escrow : Types.EscrowState,
  milestones : Types.MilestoneState,
  proposalId : Nat,
  amount : Nat,
  sequence : Nat,
) : Nat {
  switch (Milestones.create(
    directory,
    registry,
    escrow,
    milestones,
    ngo,
    proposalId,
    "Deliver books",
    "Deliver one shipment",
    amount,
    sequence,
    createdAt,
  )) {
    case (#ok(id)) { id };
    case (#err(_)) { assert false; 0 };
  };
};

suite("milestone creation", func() {
  test("NGO creates milestones and allocation is bounded", func() {
    let (directory, registry, escrow, milestones, _, proposalId) = setup();
    let first = createMilestone(directory, registry, escrow, milestones, proposalId, 200_000, 1);
    let second = createMilestone(directory, registry, escrow, milestones, proposalId, 150_000, 2);
    assert Milestones.getMilestone(milestones, first) != null;
    assert Milestones.getMilestone(milestones, second) != null;
    assert Milestones.allocated(milestones, proposalId) == 350_000;
  });

  test("corporate and unregistered callers cannot create NGO milestones", func() {
    let (directory, registry, escrow, milestones, _, proposalId) = setup();
    switch (Milestones.create(directory, registry, escrow, milestones, corporate, proposalId, "Books", "Shipment", 100_000, 1, createdAt)) {
      case (#err(#notNgo)) {};
      case (_) { assert false };
    };
    switch (Milestones.create(directory, registry, escrow, milestones, principalNumber(99), proposalId, "Books", "Shipment", 100_000, 1, createdAt)) {
      case (#err(#notNgo)) {};
      case (_) { assert false };
    };
  });

  test("invalid amounts, duplicate sequences and allocation limits are rejected", func() {
    let (directory, registry, escrow, milestones, _, proposalId) = setup();
    switch (Milestones.create(directory, registry, escrow, milestones, ngo, proposalId, "Books", "Shipment", 0, 1, createdAt)) {
      case (#err(#invalidAmount)) {};
      case (_) { assert false };
    };
    ignore createMilestone(directory, registry, escrow, milestones, proposalId, 200_000, 1);
    switch (Milestones.create(directory, registry, escrow, milestones, ngo, proposalId, "More", "Shipment", 100_000, 1, createdAt)) {
      case (#err(#duplicateSequence)) {};
      case (_) { assert false };
    };
    switch (Milestones.create(directory, registry, escrow, milestones, ngo, proposalId, "More", "Shipment", 300_001, 2, createdAt)) {
      case (#err(#allocationExceeded)) {};
      case (_) { assert false };
    };
  });

  test("milestone allocation cannot exceed verified escrow", func() {
    let (directory, registry, escrow, milestones, _, proposalId) = setup();
    ignore escrow.projectCredit.replace(1, 100_000);
    switch (Milestones.create(directory, registry, escrow, milestones, ngo, proposalId, "Books", "Shipment", 100_001, 1, createdAt)) {
      case (#err(#escrowExceeded)) {};
      case (_) { assert false };
    };
  });
});

suite("milestone plan and evidence", func() {
  test("only the project-owning corporate can approve a plan", func() {
    let (directory, registry, escrow, milestones, _, proposalId) = setup();
    ignore createMilestone(directory, registry, escrow, milestones, proposalId, 200_000, 1);
    switch (Milestones.approvePlan(directory, registry, milestones, otherCorporate, proposalId, null, createdAt)) {
      case (#err(#notOwner)) {};
      case (_) { assert false };
    };
    switch (Milestones.approvePlan(directory, registry, milestones, admin, proposalId, null, createdAt)) {
      case (#err(#notCorporate)) {};
      case (_) { assert false };
    };
    switch (Milestones.approvePlan(directory, registry, milestones, corporate, proposalId, null, createdAt)) {
      case (#ok) {};
      case (#err(_)) { assert false };
    };
  });

  test("evidence is rejected before plan approval and resubmission is allowed", func() {
    let (directory, registry, escrow, milestones, _, proposalId) = setup();
    let milestoneId = createMilestone(directory, registry, escrow, milestones, proposalId, 200_000, 1);
    switch (Milestones.submitEvidence(directory, registry, milestones, ngo, milestoneId, ["hash"], null, createdAt)) {
      case (#err(#invalidTransition)) {};
      case (_) { assert false };
    };
    switch (Milestones.approvePlan(directory, registry, milestones, corporate, proposalId, null, createdAt)) {
      case (#ok) {};
      case (#err(_)) { assert false };
    };
    switch (Milestones.submitEvidence(directory, registry, milestones, ngo, milestoneId, ["hash"], ? "proof", createdAt)) {
      case (#ok) {};
      case (#err(_)) { assert false };
    };
    switch (Milestones.decideEvidence(directory, registry, milestones, corporate, milestoneId, false, ?"insufficient", createdAt)) {
      case (#ok) {};
      case (#err(_)) { assert false };
    };
    switch (Milestones.submitEvidence(directory, registry, milestones, ngo, milestoneId, ["hash-2"], ?"resubmitted", createdAt)) {
      case (#ok) {};
      case (#err(_)) { assert false };
    };
  });

  test("unauthorized evidence decisions are rejected", func() {
    let (directory, registry, escrow, milestones, _, proposalId) = setup();
    let milestoneId = createMilestone(directory, registry, escrow, milestones, proposalId, 200_000, 1);
    ignore Milestones.approvePlan(directory, registry, milestones, corporate, proposalId, null, createdAt);
    ignore Milestones.submitEvidence(directory, registry, milestones, ngo, milestoneId, ["hash"], null, createdAt);
    switch (Milestones.decideEvidence(directory, registry, milestones, otherCorporate, milestoneId, true, null, createdAt)) {
      case (#err(#notOwner)) {};
      case (_) { assert false };
    };
  });
});

suite("milestone releases", func() {
  test("funds cannot be released before evidence approval", func() {
    let (directory, registry, escrow, milestones, _, proposalId) = setup();
    let milestoneId = createMilestone(directory, registry, escrow, milestones, proposalId, 200_000, 1);
    switch (Milestones.beginRelease(directory, registry, escrow, milestones, corporate, milestoneId, createdAt)) {
      case (#err(#invalidTransition)) {};
      case (_) { assert false };
    };
  });

  test("successful release, duplicate response and double-release prevention", func() {
    let (directory, registry, escrow, milestones, _, proposalId) = setup();
    let milestoneId = createMilestone(directory, registry, escrow, milestones, proposalId, 200_000, 1);
    ignore Milestones.approvePlan(directory, registry, milestones, corporate, proposalId, null, createdAt);
    ignore Milestones.submitEvidence(directory, registry, milestones, ngo, milestoneId, ["hash"], null, createdAt);
    ignore Milestones.decideEvidence(directory, registry, milestones, corporate, milestoneId, true, null, createdAt);
    let step = switch (Milestones.beginRelease(directory, registry, escrow, milestones, corporate, milestoneId, createdAt)) {
      case (#execute(value)) { value };
      case (_) { assert false; { milestoneId = 0; ticket = 0 } };
    };
    switch (Milestones.freezeFee(milestones, milestoneId, step.ticket, 10_000)) {
      case (#ok(_)) {};
      case (#stale(_)) { assert false };
    };
    assert Milestones.noteTransferSend(milestones, milestoneId, step.ticket);
    switch (Milestones.applyTransfer(escrow, milestones, milestoneId, step.ticket, #Ok(77), createdAt)) {
      case (#ok(view)) { assert view.blockIndex == 77 };
      case (_) { assert false };
    };
    assert Escrow.deposited(escrow, 1) == 290_000;
    assert Milestones.released(milestones, 1) == 200_000;
    switch (Milestones.beginRelease(directory, registry, escrow, milestones, corporate, milestoneId, createdAt)) {
      case (#done(view)) { assert view.blockIndex == 77 };
      case (_) { assert false };
    };
  });

  test("lost reply leaves unresolved and retry can finish", func() {
    let (directory, registry, escrow, milestones, _, proposalId) = setup();
    let milestoneId = createMilestone(directory, registry, escrow, milestones, proposalId, 200_000, 1);
    ignore Milestones.approvePlan(directory, registry, milestones, corporate, proposalId, null, createdAt);
    ignore Milestones.submitEvidence(directory, registry, milestones, ngo, milestoneId, ["hash"], null, createdAt);
    ignore Milestones.decideEvidence(directory, registry, milestones, corporate, milestoneId, true, null, createdAt);
    let first = switch (Milestones.beginRelease(directory, registry, escrow, milestones, corporate, milestoneId, createdAt)) {
      case (#execute(value)) { value };
      case (_) { assert false; { milestoneId = 0; ticket = 0 } };
    };
    switch (Milestones.freezeFee(milestones, milestoneId, first.ticket, 10_000)) {
      case (#ok(_)) {};
      case (#stale(_)) { assert false };
    };
    assert Milestones.noteTransferSend(milestones, milestoneId, first.ticket);
    switch (Milestones.noteCallLost(milestones, milestoneId, first.ticket)) {
      case (#err(#unresolved)) {};
      case (_) { assert false };
    };
    switch (Milestones.beginRelease(directory, registry, escrow, milestones, corporate, milestoneId, createdAt)) {
      case (#execute(second)) { assert second.ticket == first.ticket + 1 };
      case (_) { assert false };
    };
  });

  test("duplicate ledger response is creditable only once", func() {
    let (directory, registry, escrow, milestones, _, proposalId) = setup();
    let firstId = createMilestone(directory, registry, escrow, milestones, proposalId, 100_000, 1);
    let secondId = createMilestone(directory, registry, escrow, milestones, proposalId, 100_000, 2);
    ignore Milestones.approvePlan(directory, registry, milestones, corporate, proposalId, null, createdAt);
    for (id in [firstId, secondId].vals()) {
      ignore Milestones.submitEvidence(directory, registry, milestones, ngo, id, ["hash"], null, createdAt);
      ignore Milestones.decideEvidence(directory, registry, milestones, corporate, id, true, null, createdAt);
    };
    let firstStep = switch (Milestones.beginRelease(directory, registry, escrow, milestones, corporate, firstId, createdAt)) {
      case (#execute(value)) { value };
      case (_) { assert false; { milestoneId = 0; ticket = 0 } };
    };
    ignore Milestones.freezeFee(milestones, firstId, firstStep.ticket, 10_000);
    ignore Milestones.noteTransferSend(milestones, firstId, firstStep.ticket);
    ignore Milestones.applyTransfer(escrow, milestones, firstId, firstStep.ticket, #Err(#Duplicate({ duplicate_of = 88 })), createdAt);
    let secondStep = switch (Milestones.beginRelease(directory, registry, escrow, milestones, corporate, secondId, createdAt)) {
      case (#execute(value)) { value };
      case (_) { assert false; { milestoneId = 0; ticket = 0 } };
    };
    ignore Milestones.freezeFee(milestones, secondId, secondStep.ticket, 10_000);
    ignore Milestones.noteTransferSend(milestones, secondId, secondStep.ticket);
    switch (Milestones.applyTransfer(escrow, milestones, secondId, secondStep.ticket, #Err(#Duplicate({ duplicate_of = 88 })), createdAt)) {
      case (#err(#duplicateBlock)) {};
      case (_) { assert false };
    };
  });

  test("multiple milestones support partial releases and correct remaining escrow", func() {
    let (directory, registry, escrow, milestones, projectId, proposalId) = setup();
    let firstId = createMilestone(directory, registry, escrow, milestones, proposalId, 100_000, 1);
    let secondId = createMilestone(directory, registry, escrow, milestones, proposalId, 150_000, 2);
    ignore Milestones.approvePlan(directory, registry, milestones, corporate, proposalId, null, createdAt);
    for (id in [firstId, secondId].vals()) {
      ignore Milestones.submitEvidence(directory, registry, milestones, ngo, id, ["hash"], null, createdAt);
      ignore Milestones.decideEvidence(directory, registry, milestones, corporate, id, true, null, createdAt);
    };
    let step = switch (Milestones.beginRelease(directory, registry, escrow, milestones, corporate, firstId, createdAt)) {
      case (#execute(value)) { value };
      case (_) { assert false; { milestoneId = 0; ticket = 0 } };
    };
    ignore Milestones.freezeFee(milestones, firstId, step.ticket, 10_000);
    ignore Milestones.noteTransferSend(milestones, firstId, step.ticket);
    ignore Milestones.applyTransfer(escrow, milestones, firstId, step.ticket, #Ok(91), createdAt);
    assert Escrow.deposited(escrow, projectId) == 390_000;
    assert Milestones.released(milestones, projectId) == 100_000;
    assert Milestones.projectAllocated(milestones, projectId) == 150_000;
    assert Milestones.remainingEscrow(escrow, milestones, projectId) == 240_000;
  });
});

suite("milestone migration", func() {
  test("Phase 5 migration adds empty milestone state and preserves Phase 4 escrow", func() {
    let (directory, registry, escrow, _, projectId, proposalId) = setup();
    let migrated = Migration.migration({
      foundation = { var pingCount = 7 };
      directory = {
        var users = directory.users;
        var bootstrapped = directory.bootstrapped;
      };
      registry = {
        var projects = registry.projects;
        var proposals = registry.proposals;
        var proposalByProjectOwner = registry.proposalByProjectOwner;
        var nextProjectId = registry.nextProjectId;
        var nextProposalId = registry.nextProposalId;
      };
      escrow = {
        var ledger = escrow.ledger;
        var hasIntent = escrow.hasIntent;
        var deposits = escrow.deposits;
        var nextDepositId = escrow.nextDepositId;
        var idempotency = escrow.idempotency;
        var blockCredit = escrow.blockCredit;
        var projectCredit = escrow.projectCredit;
      };
    });
    assert migrated.foundation.pingCount == 7;
    assert migrated.escrow.projectCredit.get(projectId) == ?500_000;
    assert migrated.milestones.nextMilestoneId == 1;
    assert migrated.milestones.milestones.get(1) == null;
    assert migrated.milestones.releases.get(1) == null;
    assert proposalId > 0;
  });
});
