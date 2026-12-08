import Blob "mo:core/Blob";
import Int "mo:core/Int";
import List "mo:core/List";
import Map "mo:core/Map";
import Nat "mo:core/Nat";
import Nat8 "mo:core/Nat8";
import Nat64 "mo:core/Nat64";
import Principal "mo:core/Principal";
import { test; suite } "mo:test";
import Prim "mo:⛔";
import DepositKey "../src/backend/lib/DepositKey";
import Escrow "../src/backend/lib/Escrow";
import Icrc3 "../src/backend/lib/Icrc3";
import Migration "../src/backend/migrations/20261121_231000";
import Projects "../src/backend/lib/Projects";
import Subaccount "../src/backend/lib/Subaccount";
import Types "../src/backend/types";

func principalNumber(number : Nat) : Principal {
  Prim.principalOfBlob(
    Blob.fromArray([
      Nat8.fromNat(number / 256),
      Nat8.fromNat(number % 256),
      1,
    ])
  );
};

let corporate = Principal.fromText("aaaaa-aa");
let otherCorporate = Principal.fromText("ryjl3-tyaaa-aaaaa-aaaba-cai");
let ngo = Principal.fromText("un4fu-tqaaa-aaaab-qadjq-cai");
let admin = principalNumber(21);
let canister = principalNumber(30);
let ledgerA = principalNumber(40);
let ledgerB = principalNumber(41);
let createdAt : Int = 1_700_000_000_000_000_000;
let day : Int = 86_400_000_000_000;
let amount : Nat = 50_000_000;
let fee : Nat = 10_000;

func directoryWith(entries : [(Principal, Text, Types.Role)]) : Types.DirectoryState {
  let directory : Types.DirectoryState = {
    var users = Map.empty();
    var bootstrapped = true;
  };
  for ((principal, displayName, role) in entries.vals()) {
    directory.users.add(principal, { displayName; role });
  };
  directory;
};

func standardDirectory() : Types.DirectoryState {
  directoryWith([
    (corporate, "Acme", #corporate),
    (otherCorporate, "Northwind", #corporate),
    (ngo, "River", #ngo),
    (admin, "Installer", #admin),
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

func projectInput() : Types.ProjectInput {
  {
    title = "School kits";
    description = "Books for one classroom";
    location = "Pune";
    category = #education;
    fundingGoal = 1_000_000;
    start = createdAt;
    end = createdAt + day;
  };
};

func expectId(result : Types.ProjectIdResult) : Nat {
  switch (result) {
    case (#ok(id)) { id };
    case (#err(_)) {
      assert false;
      0;
    };
  };
};

func expectDeposit(result : Types.DepositResult) : Types.DepositView {
  switch (result) {
    case (#ok(view)) { view };
    case (#err(_)) {
      assert false;
      { depositId = 0; blockIndex = 0 };
    };
  };
};

func mustDeposit(escrow : Types.EscrowState, depositId : Nat) : Types.Deposit {
  switch (Escrow.getDeposit(escrow, depositId)) {
    case (?deposit) { deposit };
    case null {
      assert false;
      {
        id = 0;
        projectId = 0;
        payer = corporate;
        amount = 0;
        fee = null;
        memo = Blob.fromArray([1]);
        createdAtTime = 0;
        ledger = ledgerA;
        status = #prepared;
        processing = false;
        attempt = 0;
        transferSends = 0;
        reconciledBy = null;
        reconciledBlock = null;
        reconciledAt = null;
      };
    };
  };
};

func mustSubaccount(projectId : Nat) : Blob {
  switch (Subaccount.derive(projectId)) {
    case (#ok(subaccount)) { subaccount };
    case (#err) {
      assert false;
      Subaccount.zero();
    };
  };
};

func approvedProject(caller : Principal) : (Types.DirectoryState, Types.RegistryState, Types.EscrowState, Nat) {
  let directory = standardDirectory();
  let registry = emptyRegistry();
  let escrow = Escrow.empty();
  switch (Escrow.configureLedger(escrow, admin, true, ledgerA)) {
    case (#ok) {};
    case (#err(_)) { assert false };
  };
  let projectId = expectId(Projects.createProject(directory, registry, caller, projectInput(), createdAt));
  let proposalId = expectId(
    Projects.submitProposal(
      directory,
      registry,
      ngo,
      projectId,
      {
        title = "Kit delivery";
        description = "Deliver books to the classroom";
        location = "Pune";
        category = #education;
        requestedAmount = 500_000;
        start = createdAt;
        end = createdAt + day;
      },
      createdAt,
    )
  );
  switch (Projects.approveProposal(registry, caller, proposalId, createdAt)) {
    case (#ok) {};
    case (#err(_)) { assert false };
  };
  (directory, registry, escrow, projectId);
};

func executeOf(step : Escrow.Step) : { depositId : Nat; ticket : Nat } {
  switch (step) {
    case (#execute(value)) { value };
    case (_) {
      assert false;
      { depositId = 0; ticket = 0 };
    };
  };
};

func memo(byte : Nat8) : Blob {
  Blob.fromArray([byte]);
};

func account(owner : Principal, subaccount : ?Blob) : Icrc3.Value {
  switch (subaccount) {
    case null { #Array([#Blob(owner.toBlob())]) };
    case (?value) { #Array([#Blob(owner.toBlob()), #Blob(value)]) };
  };
};

func transferBlock(
  btype : ?Text,
  spender : ?{ owner : Principal; subaccount : ?Blob },
  payer : Principal,
  destinationOwner : Principal,
  destination : Blob,
  transferAmount : Nat,
  transferFee : ?Nat,
  transferMemo : ?Blob,
  created : ?Nat,
  topLevelFee : ?Nat,
  operation : ?Text,
) : Icrc3.Value {
  let tx = List.empty<(Text, Icrc3.Value)>();
  switch (spender) {
    case null {};
    case (?spenderAccount) { tx.add(("spender", account(spenderAccount.owner, spenderAccount.subaccount))) };
  };
  tx.add(("from", account(payer, null)));
  tx.add(("to", account(destinationOwner, ?destination)));
  tx.add(("amt", #Nat(transferAmount)));
  switch (transferFee) {
    case null {};
    case (?value) { tx.add(("fee", #Nat(value))) };
  };
  switch (transferMemo) {
    case null {};
    case (?value) { tx.add(("memo", #Blob(value))) };
  };
  switch (created) {
    case null {};
    case (?value) { tx.add(("ts", #Nat(value))) };
  };
  switch (operation) {
    case null {};
    case (?value) { tx.add(("op", #Text(value))) };
  };
  let fields = List.empty<(Text, Icrc3.Value)>();
  switch (btype) {
    case null {};
    case (?value) { fields.add(("btype", #Text(value))) };
  };
  fields.add(("tx", #Map(tx.toArray())));
  switch (topLevelFee) {
    case null {};
    case (?value) { fields.add(("fee", #Nat(value))) };
  };
  fields.add(("ts", #Nat(9)));
  #Map(fields.toArray());
};

func matchingBlock(projectId : Nat, transferMemo : Blob, created : Nat) : Icrc3.Value {
  transferBlock(
    ?"2xfer",
    ?{ owner = canister; subaccount = null },
    corporate,
    canister,
    mustSubaccount(projectId),
    amount,
    ?fee,
    ?transferMemo,
    ?created,
    null,
    null,
  );
};

suite("project subaccounts", func() {
  test("subaccounts are 32 bytes, deterministic, and unique", func() {
    let first = mustSubaccount(1);
    let second = mustSubaccount(2);
    let again = mustSubaccount(1);
    assert first.size() == 32;
    assert first == again;
    assert first != second;
    let firstBytes = Blob.toArray(first);
    let secondBytes = Blob.toArray(second);
    assert firstBytes[0] == 0x43 and firstBytes[1] == 0x53 and firstBytes[2] == 0x52 and firstBytes[3] == 0x01;
    var index = 4;
    while (index < 24) {
      assert firstBytes[index] == 0;
      index += 1;
    };
    assert firstBytes[31] == 1;
    assert secondBytes[31] == 2;
    let largest = mustSubaccount(Subaccount.maxProjectId);
    let largestBytes = Blob.toArray(largest);
    assert largestBytes[24] == 255 and largestBytes[31] == 255;
    assert Subaccount.derive(Subaccount.maxProjectId + 1) == #err;
  });
});

suite("deposit ledger lock", func() {
  test("the ledger can change until the first intent and then stays on that intent", func() {
    let (directory, registry, escrow, projectId) = approvedProject(corporate);
    switch (Escrow.configureLedger(escrow, admin, true, ledgerB)) {
      case (#ok) {};
      case (#err(_)) { assert false };
    };
    let step = executeOf(Escrow.beginDeposit(directory, registry, escrow, corporate, projectId, amount, memo(1), createdAt));
    let deposit = mustDeposit(escrow, step.depositId);
    assert deposit.ledger == ledgerB;
    assert deposit.processing;
    assert deposit.attempt == step.ticket;
    switch (Escrow.configureLedger(escrow, admin, true, ledgerA)) {
      case (#err(#ledgerLocked)) {};
      case (_) { assert false };
    };
    switch (Escrow.configureLedger(escrow, corporate, false, ledgerA)) {
      case (#err(#notController)) {};
      case (_) { assert false };
    };
    switch (Escrow.configureLedger(escrow, Principal.anonymous(), true, ledgerA)) {
      case (#err(#anonymous)) {};
      case (_) { assert false };
    };
  });
});

suite("deposit credit", func() {
  test("one payer, project, and key credits once, and another key can credit again", func() {
    let (directory, registry, escrow, projectId) = approvedProject(corporate);
    let first = executeOf(Escrow.beginDeposit(directory, registry, escrow, corporate, projectId, amount, memo(1), createdAt));
    switch (Escrow.beginDeposit(directory, registry, escrow, corporate, projectId, amount, memo(1), createdAt)) {
      case (#err(#inProgress)) {};
      case (_) { assert false };
    };
    switch (Escrow.freezeFee(escrow, first.depositId, first.ticket, fee)) {
      case (#ok(frozen)) { assert frozen == fee };
      case (#stale(_)) { assert false };
    };
    assert Escrow.noteTransferSend(escrow, first.depositId, first.ticket);
    let credited = expectDeposit(Escrow.applyTransfer(escrow, first.depositId, first.ticket, #Ok(8)));
    assert credited.blockIndex == 8;
    assert Escrow.deposited(escrow, projectId) == amount;
    switch (Escrow.beginDeposit(directory, registry, escrow, corporate, projectId, amount, memo(1), createdAt)) {
      case (#done(view)) { assert view.blockIndex == 8 };
      case (_) { assert false };
    };
    assert Escrow.deposited(escrow, projectId) == amount;
    let repeated = Escrow.applyTransfer(escrow, first.depositId, first.ticket, #Ok(8));
    ignore expectDeposit(repeated);
    assert Escrow.deposited(escrow, projectId) == amount;

    let second = executeOf(Escrow.beginDeposit(directory, registry, escrow, corporate, projectId, amount, memo(2), createdAt));
    switch (Escrow.freezeFee(escrow, second.depositId, second.ticket, fee)) {
      case (#ok(_)) {};
      case (#stale(_)) { assert false };
    };
    assert Escrow.noteTransferSend(escrow, second.depositId, second.ticket);
    switch (Escrow.applyTransfer(escrow, second.depositId, second.ticket, #Err(#Duplicate({ duplicate_of = 8 })))) {
      case (#err(#unresolved)) {};
      case (_) { assert false };
    };
    assert Escrow.deposited(escrow, projectId) == amount;
    let third = executeOf(Escrow.beginDeposit(directory, registry, escrow, corporate, projectId, amount, memo(3), createdAt + 1));
    switch (Escrow.freezeFee(escrow, third.depositId, third.ticket, fee)) {
      case (#ok(_)) {};
      case (#stale(_)) { assert false };
    };
    assert Escrow.noteTransferSend(escrow, third.depositId, third.ticket);
    ignore expectDeposit(Escrow.applyTransfer(escrow, third.depositId, third.ticket, #Ok(9)));
    assert Escrow.deposited(escrow, projectId) == amount * 2;
  });

  test("the same key with a different amount does not start another transfer", func() {
    let (directory, registry, escrow, projectId) = approvedProject(corporate);
    let first = executeOf(Escrow.beginDeposit(directory, registry, escrow, corporate, projectId, amount, memo(1), createdAt));
    switch (Escrow.beginDeposit(directory, registry, escrow, corporate, projectId, amount + 1, memo(1), createdAt)) {
      case (#err(#idempotencyConflict)) {};
      case (_) { assert false };
    };
    assert Escrow.getDeposit(escrow, first.depositId + 1) == null;
    assert Escrow.deposited(escrow, projectId) == 0;
  });

  test("ledger rejections and a lost reply do not credit", func() {
    let (directory, registry, escrow, projectId) = approvedProject(corporate);
    let badFee = executeOf(Escrow.beginDeposit(directory, registry, escrow, corporate, projectId, amount, memo(1), createdAt));
    switch (Escrow.freezeFee(escrow, badFee.depositId, badFee.ticket, fee)) {
      case (#ok(_)) {};
      case (#stale(_)) { assert false };
    };
    assert Escrow.noteTransferSend(escrow, badFee.depositId, badFee.ticket);
    switch (Escrow.applyTransfer(escrow, badFee.depositId, badFee.ticket, #Err(#BadFee({ expected_fee = 10_000 })))) {
      case (#err(#badFee({ expectedFee = 10_000 }))) {};
      case (_) { assert false };
    };
    switch (Escrow.beginFinalize(directory, registry, escrow, corporate, false, badFee.depositId)) {
      case (#err(#badFee(_))) {};
      case (_) { assert false };
    };

    let short = executeOf(Escrow.beginDeposit(directory, registry, escrow, corporate, projectId, amount, memo(2), createdAt));
    ignore Escrow.rejectLocal(escrow, short.depositId, short.ticket, #insufficientAllowance({ allowance = 1 }));
    assert Escrow.deposited(escrow, projectId) == 0;
    assert mustDeposit(escrow, short.depositId).transferSends == 0;

    let poor = executeOf(Escrow.beginDeposit(directory, registry, escrow, corporate, projectId, amount, memo(3), createdAt));
    switch (Escrow.freezeFee(escrow, poor.depositId, poor.ticket, fee)) {
      case (#ok(_)) {};
      case (#stale(_)) { assert false };
    };
    assert Escrow.noteTransferSend(escrow, poor.depositId, poor.ticket);
    switch (Escrow.applyTransfer(escrow, poor.depositId, poor.ticket, #Err(#InsufficientFunds({ balance = 1 })))) {
      case (#err(#insufficientFunds({ balance = 1 }))) {};
      case (_) { assert false };
    };
    assert Escrow.deposited(escrow, projectId) == 0;
  });

  test("a lost reply stays unresolved and a later ticket can finish the frozen arguments", func() {
    let (directory, registry, escrow, projectId) = approvedProject(corporate);
    let started = executeOf(Escrow.beginDeposit(directory, registry, escrow, corporate, projectId, amount, memo(4), createdAt));
    switch (Escrow.freezeFee(escrow, started.depositId, started.ticket, fee)) {
      case (#ok(frozen)) { assert frozen == fee };
      case (#stale(_)) { assert false };
    };
    assert Escrow.noteTransferSend(escrow, started.depositId, started.ticket);
    switch (Escrow.noteCallLost(escrow, started.depositId, started.ticket)) {
      case (#err(#unresolved)) {};
      case (_) { assert false };
    };
    let frozen = mustDeposit(escrow, started.depositId);
    assert frozen.fee == ?fee;
    assert frozen.ledger == ledgerA;
    assert frozen.memo == memo(4);
    assert frozen.createdAtTime == Nat64.fromNat(Int.abs(createdAt));
    let resumed = executeOf(Escrow.beginFinalize(directory, registry, escrow, corporate, false, started.depositId));
    assert resumed.ticket == started.ticket + 1;
    ignore Escrow.applyTransfer(escrow, started.depositId, started.ticket, #Ok(11));
    assert Escrow.deposited(escrow, projectId) == 0;
    assert Escrow.noteTransferSend(escrow, resumed.depositId, resumed.ticket);
    ignore expectDeposit(Escrow.applyTransfer(escrow, resumed.depositId, resumed.ticket, #Ok(11)));
    assert Escrow.deposited(escrow, projectId) == amount;
    switch (Escrow.beginFinalize(directory, registry, escrow, admin, true, started.depositId)) {
      case (#done(view)) { assert view.blockIndex == 11 };
      case (_) { assert false };
    };
    assert Escrow.deposited(escrow, projectId) == amount;
  });

  test("the first TooOld rejects and a later TooOld stays unresolved", func() {
    let (directory, registry, escrow, projectId) = approvedProject(corporate);
    let first = executeOf(Escrow.beginDeposit(directory, registry, escrow, corporate, projectId, amount, memo(5), createdAt));
    switch (Escrow.freezeFee(escrow, first.depositId, first.ticket, fee)) {
      case (#ok(_)) {};
      case (#stale(_)) { assert false };
    };
    assert Escrow.noteTransferSend(escrow, first.depositId, first.ticket);
    switch (Escrow.applyTransfer(escrow, first.depositId, first.ticket, #Err(#TooOld))) {
      case (#err(#tooOld)) {};
      case (_) { assert false };
    };
    assert Escrow.deposited(escrow, projectId) == 0;

    let retry = executeOf(Escrow.beginDeposit(directory, registry, escrow, corporate, projectId, amount, memo(6), createdAt));
    switch (Escrow.freezeFee(escrow, retry.depositId, retry.ticket, fee)) {
      case (#ok(_)) {};
      case (#stale(_)) { assert false };
    };
    assert Escrow.noteTransferSend(escrow, retry.depositId, retry.ticket);
    switch (Escrow.noteCallLost(escrow, retry.depositId, retry.ticket)) {
      case (#err(#unresolved)) {};
      case (_) { assert false };
    };
    let takeover = executeOf(Escrow.beginFinalize(directory, registry, escrow, corporate, false, retry.depositId));
    assert Escrow.noteTransferSend(escrow, takeover.depositId, takeover.ticket);
    switch (Escrow.applyTransfer(escrow, takeover.depositId, takeover.ticket, #Err(#TooOld))) {
      case (#err(#unresolved)) {};
      case (_) { assert false };
    };
    switch (mustDeposit(escrow, retry.depositId).status) {
      case (#unresolved) {};
      case (_) { assert false };
    };
    ignore Escrow.applyTransfer(escrow, retry.depositId, retry.ticket, #Ok(12));
    assert Escrow.deposited(escrow, projectId) == 0;
    assert mustDeposit(escrow, retry.depositId).transferSends == 2;
    assert mustDeposit(escrow, retry.depositId).fee == ?fee;
  });
});

suite("deposit eligibility", func() {
  test("only the creating corporate can fund an active project with an approved proposal", func() {
    let directory = standardDirectory();
    let registry = emptyRegistry();
    let escrow = Escrow.empty();
    switch (Escrow.configureLedger(escrow, admin, true, ledgerA)) {
      case (#ok) {};
      case (#err(_)) { assert false };
    };
    let projectId = expectId(Projects.createProject(directory, registry, corporate, projectInput(), createdAt));
    switch (Escrow.beginDeposit(directory, registry, escrow, corporate, projectId, amount, memo(1), createdAt)) {
      case (#err(#proposalNotApproved)) {};
      case (_) { assert false };
    };
    let proposalId = expectId(
      Projects.submitProposal(
        directory,
        registry,
        ngo,
        projectId,
        {
          title = "Kit delivery";
          description = "Deliver books to the classroom";
          location = "Pune";
          category = #education;
          requestedAmount = 500_000;
          start = createdAt;
          end = createdAt + day;
        },
        createdAt,
      )
    );
    switch (Projects.approveProposal(registry, corporate, proposalId, createdAt)) {
      case (#ok) {};
      case (#err(_)) { assert false };
    };
    switch (Escrow.beginDeposit(directory, registry, escrow, Principal.anonymous(), projectId, amount, memo(1), createdAt)) {
      case (#err(#anonymous)) {};
      case (_) { assert false };
    };
    switch (Escrow.beginDeposit(directory, registry, escrow, ngo, projectId, amount, memo(1), createdAt)) {
      case (#err(#notCorporate)) {};
      case (_) { assert false };
    };
    switch (Escrow.beginDeposit(directory, registry, escrow, otherCorporate, projectId, amount, memo(1), createdAt)) {
      case (#err(#notOwner)) {};
      case (_) { assert false };
    };
    switch (Escrow.beginDeposit(directory, registry, escrow, corporate, projectId, 0, memo(1), createdAt)) {
      case (#err(#invalidAmount)) {};
      case (_) { assert false };
    };
    switch (Escrow.beginDeposit(directory, registry, escrow, corporate, projectId, amount, "", createdAt)) {
      case (#err(#invalidIdempotencyKey)) {};
      case (_) { assert false };
    };
    switch (Projects.cancelProject(directory, registry, corporate, projectId, createdAt)) {
      case (#ok) {};
      case (#err(_)) { assert false };
    };
    switch (Escrow.beginDeposit(directory, registry, escrow, corporate, projectId, amount, memo(1), createdAt)) {
      case (#err(#projectNotOpen)) {};
      case (_) { assert false };
    };
    assert Escrow.deposited(escrow, projectId) == 0;
  });

  test("a project id that does not fit in eight bytes is rejected", func() {
    let (directory, registry, escrow, _) = approvedProject(corporate);
    registry.nextProjectId := Subaccount.maxProjectId + 1;
    let projectId = expectId(Projects.createProject(directory, registry, corporate, projectInput(), createdAt));
    let proposalId = expectId(
      Projects.submitProposal(
        directory,
        registry,
        ngo,
        projectId,
        {
          title = "Kit delivery";
          description = "Deliver books to the classroom";
          location = "Pune";
          category = #education;
          requestedAmount = 500_000;
          start = createdAt;
          end = createdAt + day;
        },
        createdAt,
      )
    );
    switch (Projects.approveProposal(registry, corporate, proposalId, createdAt)) {
      case (#ok) {};
      case (#err(_)) { assert false };
    };
    switch (Escrow.beginDeposit(directory, registry, escrow, corporate, projectId, amount, memo(1), createdAt)) {
      case (#err(#invalidProjectId)) {};
      case (_) { assert false };
    };
  });
});

suite("ICRC-3 reconciliation", func() {
  test("a matching 2xfer credits once and weaker blocks do not", func() {
    let (directory, registry, escrow, projectId) = approvedProject(corporate);
    let started = executeOf(Escrow.beginDeposit(directory, registry, escrow, corporate, projectId, amount, memo(7), createdAt));
    switch (Escrow.freezeFee(escrow, started.depositId, started.ticket, fee)) {
      case (#ok(_)) {};
      case (#stale(_)) { assert false };
    };
    assert Escrow.noteTransferSend(escrow, started.depositId, started.ticket);
    switch (Escrow.noteCallLost(escrow, started.depositId, started.ticket)) {
      case (#err(#unresolved)) {};
      case (_) { assert false };
    };
    let created = Nat64.toNat(mustDeposit(escrow, started.depositId).createdAtTime);
    switch (Escrow.beginReconcile(escrow, corporate, false, started.depositId)) {
      case (#err(#notController)) {};
      case (_) { assert false };
    };
    switch (Escrow.beginReconcile(escrow, Principal.anonymous(), true, started.depositId)) {
      case (#err(#anonymous)) {};
      case (_) { assert false };
    };
    let block = matchingBlock(projectId, memo(7), created);
    let reconciledAt : Int = 1_700_000_000_000_000_100;
    let credited = expectDeposit(
      Escrow.completeReconcile(escrow, canister, started.depositId, 15, block, admin, reconciledAt)
    );
    assert credited.blockIndex == 15;
    assert Escrow.deposited(escrow, projectId) == amount;
    let recorded = mustDeposit(escrow, started.depositId);
    assert recorded.reconciledBy == ?admin;
    assert recorded.reconciledBlock == ?15;
    assert recorded.reconciledAt == ?reconciledAt;
    ignore expectDeposit(Escrow.completeReconcile(escrow, canister, started.depositId, 15, block, admin, reconciledAt + 1));
    assert Escrow.deposited(escrow, projectId) == amount;
    assert mustDeposit(escrow, started.depositId).reconciledAt == ?reconciledAt;

    let other = executeOf(Escrow.beginDeposit(directory, registry, escrow, corporate, projectId, amount, memo(8), createdAt));
    switch (Escrow.freezeFee(escrow, other.depositId, other.ticket, fee)) {
      case (#ok(_)) {};
      case (#stale(_)) { assert false };
    };
    assert Escrow.noteTransferSend(escrow, other.depositId, other.ticket);
    ignore Escrow.noteCallLost(escrow, other.depositId, other.ticket);
    let otherCreated = Nat64.toNat(mustDeposit(escrow, other.depositId).createdAtTime);
    let failures = [
      transferBlock(?"1xfer", ?{ owner = canister; subaccount = null }, corporate, canister, mustSubaccount(projectId), amount, ?fee, ?memo(8), ?otherCreated, null, null),
      transferBlock(?"2approve", ?{ owner = canister; subaccount = null }, corporate, canister, mustSubaccount(projectId), amount, ?fee, ?memo(8), ?otherCreated, null, null),
      transferBlock(null, ?{ owner = canister; subaccount = null }, corporate, canister, mustSubaccount(projectId), amount, ?fee, ?memo(8), ?otherCreated, null, ?"xfer"),
      transferBlock(?"2xfer", null, corporate, canister, mustSubaccount(projectId), amount, ?fee, ?memo(8), ?otherCreated, null, null),
      transferBlock(?"2xfer", ?{ owner = canister; subaccount = ?mustSubaccount(99) }, corporate, canister, mustSubaccount(projectId), amount, ?fee, ?memo(8), ?otherCreated, null, null),
      transferBlock(?"2xfer", ?{ owner = admin; subaccount = null }, corporate, canister, mustSubaccount(projectId), amount, ?fee, ?memo(8), ?otherCreated, null, null),
      transferBlock(?"2xfer", ?{ owner = canister; subaccount = null }, otherCorporate, canister, mustSubaccount(projectId), amount, ?fee, ?memo(8), ?otherCreated, null, null),
      transferBlock(?"2xfer", ?{ owner = canister; subaccount = null }, corporate, canister, mustSubaccount(99), amount, ?fee, ?memo(8), ?otherCreated, null, null),
      transferBlock(?"2xfer", ?{ owner = canister; subaccount = null }, corporate, canister, mustSubaccount(projectId), amount + 1, ?fee, ?memo(8), ?otherCreated, null, null),
      transferBlock(?"2xfer", ?{ owner = canister; subaccount = null }, corporate, canister, mustSubaccount(projectId), amount, null, ?memo(8), ?otherCreated, null, null),
      transferBlock(?"2xfer", ?{ owner = canister; subaccount = null }, corporate, canister, mustSubaccount(projectId), amount, ?fee, null, ?otherCreated, null, null),
      transferBlock(?"2xfer", ?{ owner = canister; subaccount = null }, corporate, canister, mustSubaccount(projectId), amount, ?fee, ?memo(8), null, null, null),
    ];
    for (candidate in failures.vals()) {
      switch (Escrow.completeReconcile(escrow, canister, other.depositId, 16, candidate, admin, reconciledAt)) {
        case (#err(#unresolved)) {};
        case (_) { assert false };
      };
    };
    assert Escrow.deposited(escrow, projectId) == amount;
    let topLevelFee = transferBlock(?"2xfer", ?{ owner = canister; subaccount = null }, corporate, canister, mustSubaccount(projectId), amount, null, ?memo(8), ?otherCreated, ?fee, null);
    ignore expectDeposit(Escrow.completeReconcile(escrow, canister, other.depositId, 16, topLevelFee, admin, reconciledAt));
    assert Escrow.deposited(escrow, projectId) == amount * 2;
    switch (Escrow.completeReconcile(escrow, canister, started.depositId, 16, topLevelFee, admin, reconciledAt)) {
      case (#ok(view)) { assert view.blockIndex == 15 };
      case (#err(_)) { assert false };
    };
    assert Escrow.deposited(escrow, projectId) == amount * 2;
  });

  test("reconciliation evidence rules reject a ledger that cannot prove a 2xfer", func() {
    assert Icrc3.isDefaultAccount({ owner = canister.toBlob(); subaccount = ?Subaccount.zero() }, canister);
    assert Icrc3.isDefaultAccount({ owner = canister.toBlob(); subaccount = null }, canister);
    assert not Icrc3.isDefaultAccount({ owner = canister.toBlob(); subaccount = ?mustSubaccount(99) }, canister);
    assert Icrc3.canReconcile(["ICRC-1", "ICRC-2", "ICRC-3"], ["1xfer", "2xfer", "2approve"]);
    assert not Icrc3.canReconcile(["ICRC-1", "ICRC-2"], ["2xfer"]);
    assert not Icrc3.canReconcile(["ICRC-3"], ["1xfer"]);
    assert Icrc3.covers([{ start = 10; length = 5 }], 14);
    assert not Icrc3.covers([{ start = 10; length = 5 }], 15);
    assert not Icrc3.covers([], 10);
  });

  test("an intent that is still processing cannot be reconciled", func() {
    let (directory, registry, escrow, projectId) = approvedProject(corporate);
    let started = executeOf(Escrow.beginDeposit(directory, registry, escrow, corporate, projectId, amount, memo(9), createdAt));
    switch (Escrow.beginReconcile(escrow, admin, true, started.depositId)) {
      case (#err(#inProgress)) {};
      case (_) { assert false };
    };
    assert Escrow.deposited(escrow, projectId) == 0;
  });
});

suite("deposit pages and migration", func() {
  test("deposit pages use an exclusive id cursor", func() {
    let (directory, registry, escrow, projectId) = approvedProject(corporate);
    var byte : Nat8 = 1;
    while (byte <= 3) {
      let started = executeOf(Escrow.beginDeposit(directory, registry, escrow, corporate, projectId, amount, memo(byte), createdAt));
      switch (Escrow.freezeFee(escrow, started.depositId, started.ticket, fee)) {
        case (#ok(_)) {};
        case (#stale(_)) { assert false };
      };
      assert Escrow.noteTransferSend(escrow, started.depositId, started.ticket);
      ignore expectDeposit(Escrow.applyTransfer(escrow, started.depositId, started.ticket, #Ok(Nat8.toNat(byte))));
      byte += 1;
    };
    switch (Escrow.listByProject(escrow, projectId, null, 2)) {
      case (#ok(page)) {
        assert page.items.size() == 2;
        assert page.items[0].id == 1 and page.items[1].id == 2;
        assert page.next == ?2;
      };
      case (#err(_)) { assert false };
    };
    switch (Escrow.listByProject(escrow, projectId, ?2, 2)) {
      case (#ok(page)) {
        assert page.items.size() == 1;
        assert page.items[0].id == 3;
        assert page.next == null;
      };
      case (#err(_)) { assert false };
    };
    switch (Escrow.listByProject(escrow, projectId, null, 0)) {
      case (#err(#invalidPage)) {};
      case (_) { assert false };
    };
  });

  test("migration keeps phase 3 records and starts with empty escrow", func() {
    let (directory, registry, _, projectId) = approvedProject(corporate);
    let migrated = Migration.migration({
      foundation = { var pingCount = 4 };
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
    });
    assert migrated.foundation.pingCount == 4;
    assert migrated.directory.bootstrapped;
    switch (migrated.registry.projects.get(projectId)) {
      case (?project) { assert project.creator == corporate and project.approvedProposalId != null };
      case null { assert false };
    };
    assert migrated.escrow.ledger == null;
    assert not migrated.escrow.hasIntent;
    assert migrated.escrow.nextDepositId == 1;
    assert migrated.escrow.deposits.get(1) == null;
    assert DepositKey.compare({ payer = corporate; projectId = 1; memo = memo(1) }, { payer = corporate; projectId = 1; memo = memo(1) }) == #equal;
  });
});
