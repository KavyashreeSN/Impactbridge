import Int "mo:core/Int";
import List "mo:core/List";
import Nat "mo:core/Nat";
import Principal "mo:core/Principal";
import Time "mo:core/Time";
import EscrowLib "../lib/Escrow";
import Icrc3 "../lib/Icrc3";
import Subaccount "../lib/Subaccount";
import Types "../types";

// ICRC-2 pulls into a canister-owned project subaccount.
// Reconciliation reads ICRC-3 through replicated calls. There is no withdrawal.
mixin (
  directory : Types.DirectoryState,
  registry : Types.RegistryState,
  escrow : Types.EscrowState,
  canister : () -> Principal,
) {
  type Account = {
    owner : Principal;
    subaccount : ?Blob;
  };

  type Allowance = {
    allowance : Nat;
    expires_at : ?Nat64;
  };

  type Range = { start : Nat; length : Nat };

  type BlockValue = Icrc3.Value;

  type GetBlocksResult = {
    log_length : Nat;
    blocks : [{ id : Nat; block : BlockValue }];
    archived_blocks : [{
      args : [Range];
      callback : shared [Range] -> async GetBlocksResult;
    }];
  };

  // Declared without `query` so the calls are replicated.
  type Ledger = actor {
    icrc1_fee : () -> async Nat;
    icrc2_allowance : shared { account : Account; spender : Account } -> async Allowance;
    icrc2_transfer_from : shared {
      spender_subaccount : ?Blob;
      from : Account;
      to : Account;
      amount : Nat;
      fee : ?Nat;
      memo : ?Blob;
      created_at_time : ?Nat64;
    } -> async {
      #Ok : Nat;
      #Err : EscrowLib.TransferFromError;
    };
    icrc1_supported_standards : () -> async [{ name : Text; url : Text }];
    icrc3_supported_block_types : () -> async [{ block_type : Text; url : Text }];
    icrc3_get_blocks : shared [Range] -> async GetBlocksResult;
  };

  public shared ({ caller }) func configureLedger(ledger : Principal) : async { #ok; #err : Types.DepositError } {
    EscrowLib.configureLedger(escrow, caller, caller.isController(), ledger);
  };

  public query func getDepositAccount(projectId : Nat) : async ?Types.EscrowAccount {
    EscrowLib.depositAccount(registry, canister(), projectId);
  };

  public query func getProjectEscrow(projectId : Nat) : async ?Types.ProjectEscrow {
    EscrowLib.projectEscrow(registry, escrow, canister(), projectId);
  };

  public query func getDeposit(depositId : Nat) : async ?Types.Deposit {
    EscrowLib.getDeposit(escrow, depositId);
  };

  public query func listDepositsByProject(projectId : Nat, cursor : ?Nat, limit : Nat) : async Types.DepositPageResult {
    EscrowLib.listByProject(escrow, projectId, cursor, limit);
  };

  public shared ({ caller }) func deposit(
    projectId : Nat,
    amount : Nat,
    idempotencyKey : Blob,
  ) : async Types.DepositResult {
    switch (EscrowLib.beginDeposit(directory, registry, escrow, caller, projectId, amount, idempotencyKey, Time.now())) {
      case (#err(error)) { #err(error) };
      case (#done(view)) { #ok(view) };
      case (#execute(step)) { await pull(step.depositId, step.ticket) };
    };
  };

  public shared ({ caller }) func finalizeDeposit(depositId : Nat) : async Types.DepositResult {
    switch (EscrowLib.beginFinalize(directory, registry, escrow, caller, caller.isController(), depositId)) {
      case (#err(error)) { #err(error) };
      case (#done(view)) { #ok(view) };
      case (#execute(step)) { await pull(step.depositId, step.ticket) };
    };
  };

  public shared ({ caller }) func reconcileDeposit(depositId : Nat, blockIndex : Nat) : async Types.DepositResult {
    switch (EscrowLib.beginReconcile(escrow, caller, caller.isController(), depositId)) {
      case (#err(error)) { #err(error) };
      case (#done(view)) { #ok(view) };
      case (#execute(_)) {
        switch (EscrowLib.getDeposit(escrow, depositId)) {
          case null { #err(#notFound) };
          case (?intent) {
            switch (await readVerifiedBlock(intent.ledger, blockIndex)) {
              case null { #err(#unresolved) };
              case (?block) {
                EscrowLib.completeReconcile(
                  escrow,
                  canister(),
                  depositId,
                  blockIndex,
                  block,
                  caller,
                  Time.now(),
                );
              };
            };
          };
        };
      };
    };
  };

  func pull(depositId : Nat, ticket : Nat) : async Types.DepositResult {
    switch (EscrowLib.getDeposit(escrow, depositId)) {
      case null { #err(#notFound) };
      case (?intent) {
        if (intent.attempt != ticket) { EscrowLib.inspect(escrow, depositId) } else {
          let self = canister();
          let ledger : Ledger = actor (intent.ledger.toText());
          switch (Subaccount.derive(intent.projectId)) {
            case (#err) { #err(#invalidProjectId) };
            case (#ok(destination)) {
              let feeResult = await frozenFee(ledger, depositId, ticket, intent.fee);
              switch (feeResult) {
                case (#err(error)) { error };
                case (#ok(fee)) {
                  switch (await checkedAllowance(ledger, depositId, ticket, self, fee)) {
                    case (#err(error)) { error };
                    case (#ok) { await sendPull(ledger, depositId, ticket, self, destination) };
                  };
                };
              };
            };
          };
        };
      };
    };
  };

  func frozenFee(
    ledger : Ledger,
    depositId : Nat,
    ticket : Nat,
    existing : ?Nat,
  ) : async { #ok : Nat; #err : Types.DepositResult } {
    switch (existing) {
      case (?fee) { #ok(fee) };
      case null {
        try {
          let read = await ledger.icrc1_fee();
          switch (EscrowLib.freezeFee(escrow, depositId, ticket, read)) {
            case (#ok(fee)) { #ok(fee) };
            case (#stale(result)) { #err(result) };
          };
        } catch (_) {
          #err(EscrowLib.noteCallLost(escrow, depositId, ticket));
        };
      };
    };
  };

  func checkedAllowance(
    ledger : Ledger,
    depositId : Nat,
    ticket : Nat,
    self : Principal,
    fee : Nat,
  ) : async { #ok; #err : Types.DepositResult } {
    switch (EscrowLib.getDeposit(escrow, depositId)) {
      case null { #err(#err(#notFound)) };
      case (?intent) {
        if (intent.attempt != ticket) { #err(EscrowLib.inspect(escrow, depositId)) } else if (intent.transferSends > 0) {
          #ok;
        } else {
          try {
            let allowance = await ledger.icrc2_allowance({
              account = { owner = intent.payer; subaccount = null };
              spender = { owner = self; subaccount = null };
            });
            let now = Int.abs(Time.now()).toNat64();
            switch (EscrowLib.allowanceProblem(allowance, intent.amount + fee, now)) {
              case null { #ok };
              case (?reason) { #err(EscrowLib.rejectLocal(escrow, depositId, ticket, reason)) };
            };
          } catch (_) {
            #err(EscrowLib.noteCallLost(escrow, depositId, ticket));
          };
        };
      };
    };
  };

  func sendPull(
    ledger : Ledger,
    depositId : Nat,
    ticket : Nat,
    self : Principal,
    destination : Blob,
  ) : async Types.DepositResult {
    switch (EscrowLib.getDeposit(escrow, depositId)) {
      case null { #err(#notFound) };
      case (?intent) {
        if (not EscrowLib.noteTransferSend(escrow, depositId, ticket)) {
          EscrowLib.inspect(escrow, depositId);
        } else {
          try {
            let result = await ledger.icrc2_transfer_from({
              spender_subaccount = null;
              from = { owner = intent.payer; subaccount = null };
              to = { owner = self; subaccount = ?destination };
              amount = intent.amount;
              fee = intent.fee;
              memo = ?intent.memo;
              created_at_time = ?intent.createdAtTime;
            });
            EscrowLib.applyTransfer(escrow, depositId, ticket, result);
          } catch (_) {
            EscrowLib.noteCallLost(escrow, depositId, ticket);
          };
        };
      };
    };
  };

  // Follows only a callback returned by the same get_blocks response.
  func readVerifiedBlock(ledgerId : Principal, blockIndex : Nat) : async ?BlockValue {
    let ledger : Ledger = actor (ledgerId.toText());
    try {
      let standards = await ledger.icrc1_supported_standards();
      let blockTypes = await ledger.icrc3_supported_block_types();
      if (not Icrc3.canReconcile(standardNames(standards), blockTypeNames(blockTypes))) {
        return null;
      };
      var response = await ledger.icrc3_get_blocks([{ start = blockIndex; length = 1 }]);
      var hops = 0;
      loop {
        switch (blockAt(response.blocks, blockIndex)) {
          case (?block) { return ?block };
          case null {
            if (hops >= 3) { return null };
            switch (coveringCallback(response.archived_blocks, blockIndex)) {
              case null { return null };
              case (?archived) {
                hops += 1;
                response := await archived.callback(archived.args);
              };
            };
          };
        };
      };
    } catch (_) {
      null;
    };
  };

  func standardNames(standards : [{ name : Text; url : Text }]) : [Text] {
    let items = List.empty<Text>();
    for (standard in standards.values()) { items.add(standard.name) };
    items.toArray();
  };

  func blockTypeNames(blockTypes : [{ block_type : Text; url : Text }]) : [Text] {
    let items = List.empty<Text>();
    for (blockType in blockTypes.values()) { items.add(blockType.block_type) };
    items.toArray();
  };

  func blockAt(blocks : [{ id : Nat; block : BlockValue }], blockIndex : Nat) : ?BlockValue {
    for (item in blocks.values()) {
      if (item.id == blockIndex) { return ?item.block };
    };
    null;
  };

  func coveringCallback(
    archived : [{
      args : [Range];
      callback : shared [Range] -> async GetBlocksResult;
    }],
    blockIndex : Nat,
  ) : ?{
    args : [Range];
    callback : shared [Range] -> async GetBlocksResult;
  } {
    for (entry in archived.values()) {
      if (Icrc3.covers(entry.args, blockIndex)) { return ?entry };
    };
    null;
  };

};
