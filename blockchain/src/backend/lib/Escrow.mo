import Int "mo:core/Int";
import List "mo:core/List";
import Map "mo:core/Map";
import Nat "mo:core/Nat";
import Nat64 "mo:core/Nat64";
import Principal "mo:core/Principal";
import DepositKey "DepositKey";
import Icrc3 "Icrc3";
import Subaccount "Subaccount";
import Types "../types";

// Deposit rules that do not call the ledger. The mixin performs the calls.
module {
  public type Step = {
    #err : Types.DepositError;
    #done : Types.DepositView;
    #execute : { depositId : Nat; ticket : Nat };
  };

  public type Allowance = {
    allowance : Nat;
    expires_at : ?Nat64;
  };

  public type TransferFromError = {
    #BadFee : { expected_fee : Nat };
    #BadBurn : { min_burn_amount : Nat };
    #InsufficientFunds : { balance : Nat };
    #InsufficientAllowance : { allowance : Nat };
    #TooOld;
    #CreatedInFuture : { ledger_time : Nat64 };
    #Duplicate : { duplicate_of : Nat };
    #TemporarilyUnavailable;
    #GenericError : { error_code : Nat; message : Text };
  };

  public type TransferFromResult = {
    #Ok : Nat;
    #Err : TransferFromError;
  };

  public func empty() : Types.EscrowState {
    {
      var ledger = null;
      var hasIntent = false;
      var deposits = Map.empty();
      var nextDepositId = 1;
      var idempotency = Map.empty();
      var blockCredit = Map.empty();
      var projectCredit = Map.empty();
    };
  };

  public func configureLedger(
    escrow : Types.EscrowState,
    caller : Principal,
    isController : Bool,
    ledger : Principal,
  ) : { #ok; #err : Types.DepositError } {
    if (caller.isAnonymous()) { #err(#anonymous) } else if (not isController) {
      #err(#notController);
    } else if (escrow.hasIntent) { #err(#ledgerLocked) } else {
      escrow.ledger := ?ledger;
      #ok;
    };
  };

  public func depositAccount(
    registry : Types.RegistryState,
    self : Principal,
    projectId : Nat,
  ) : ?Types.EscrowAccount {
    switch (registry.projects.get(projectId)) {
      case null { null };
      case (?_) { accountFor(self, projectId) };
    };
  };

  public func projectEscrow(
    registry : Types.RegistryState,
    escrow : Types.EscrowState,
    self : Principal,
    projectId : Nat,
  ) : ?Types.ProjectEscrow {
    switch (accountFor(self, projectId)) {
      case null { null };
      case (?account) {
        switch (registry.projects.get(projectId)) {
          case null { null };
          case (?_) {
            ?{
              depositedE8s = deposited(escrow, projectId);
              account;
            };
          };
        };
      };
    };
  };

  public func getDeposit(escrow : Types.EscrowState, depositId : Nat) : ?Types.Deposit {
    escrow.deposits.get(depositId);
  };

  public func inspect(escrow : Types.EscrowState, depositId : Nat) : Types.DepositResult {
    switch (escrow.deposits.get(depositId)) {
      case null { #err(#notFound) };
      case (?deposit) { view(deposit) };
    };
  };

  public func listByProject(
    escrow : Types.EscrowState,
    projectId : Nat,
    cursor : ?Nat,
    limit : Nat,
  ) : Types.DepositPageResult {
    if (limit < 1 or limit > 20) { #err(#invalidPage) } else {
      let start = switch (cursor) {
        case null { 1 };
        case (?cursorId) {
          if (cursorId >= escrow.nextDepositId) { escrow.nextDepositId } else { cursorId + 1 };
        };
      };
      let items = List.empty<Types.Deposit>();
      var id = start;
      var taken = 0;
      var last : ?Nat = null;
      while (id < escrow.nextDepositId and taken < limit) {
        switch (escrow.deposits.get(id)) {
          case (?deposit) {
            if (deposit.projectId == projectId) {
              items.add(deposit);
              taken += 1;
              last := ?id;
            };
          };
          case null {};
        };
        id += 1;
      };
      var more = false;
      while (id < escrow.nextDepositId and not more) {
        switch (escrow.deposits.get(id)) {
          case (?deposit) { if (deposit.projectId == projectId) { more := true } };
          case null {};
        };
        id += 1;
      };
      #ok({
        items = items.toArray();
        next = if (more) { last } else { null };
      });
    };
  };

  public func deposited(escrow : Types.EscrowState, projectId : Nat) : Nat {
    switch (escrow.projectCredit.get(projectId)) {
      case null { 0 };
      case (?amount) { amount };
    };
  };

  public func debit(
    escrow : Types.EscrowState,
    projectId : Nat,
    amount : Nat,
  ) : Bool {
    switch (escrow.projectCredit.get(projectId)) {
      case null { false };
      case (?current) {
        if (current < amount) { false } else {
          ignore escrow.projectCredit.replace(projectId, current - amount);
          true;
        };
      };
    };
  };

  public func beginDeposit(
    directory : Types.DirectoryState,
    registry : Types.RegistryState,
    escrow : Types.EscrowState,
    caller : Principal,
    projectId : Nat,
    amount : Nat,
    memo : Blob,
    now : Int,
  ) : Step {
    switch (eligible(directory, registry, caller, projectId)) {
      case (#err(error)) { #err(error) };
      case (#ok) {
        let memoSize = memo.size();
        if (amount == 0) { #err(#invalidAmount) } else if (memoSize < 1 or memoSize > 32) {
          #err(#invalidIdempotencyKey);
        } else {
          switch (escrow.ledger) {
            case null { #err(#ledgerNotConfigured) };
            case (?ledger) {
              let key : DepositKey.Key = { payer = caller; projectId; memo };
              switch (escrow.idempotency.get(key)) {
                case (?existingId) {
                  switch (escrow.deposits.get(existingId)) {
                    case null { #err(#notFound) };
                    case (?existing) {
                      if (existing.amount != amount) { #err(#idempotencyConflict) } else {
                        claim(escrow, existing, false);
                      };
                    };
                  };
                };
                case null {
                  let id = escrow.nextDepositId;
                  escrow.nextDepositId += 1;
                  let deposit : Types.Deposit = {
                    id;
                    projectId;
                    payer = caller;
                    amount;
                    fee = null;
                    memo;
                    createdAtTime = Int.abs(now).toNat64();
                    ledger;
                    status = #prepared;
                    processing = false;
                    attempt = 0;
                    transferSends = 0;
                    reconciledBy = null;
                    reconciledBlock = null;
                    reconciledAt = null;
                  };
                  escrow.deposits.add(id, deposit);
                  escrow.idempotency.add(key, id);
                  escrow.hasIntent := true;
                  claim(escrow, deposit, false);
                };
              };
            };
          };
        };
      };
    };
  };

  // The payer who created the project, or a controller, may finish a stuck intent.
  public func beginFinalize(
    directory : Types.DirectoryState,
    registry : Types.RegistryState,
    escrow : Types.EscrowState,
    caller : Principal,
    isController : Bool,
    depositId : Nat,
  ) : Step {
    if (caller.isAnonymous()) { #err(#anonymous) } else {
      switch (escrow.deposits.get(depositId)) {
        case null { #err(#notFound) };
        case (?deposit) {
          if (not isController and not payerOwns(directory, registry, caller, deposit)) {
            #err(#notOwner);
          } else {
            claim(escrow, deposit, true);
          };
        };
      };
    };
  };

  public func beginReconcile(
    escrow : Types.EscrowState,
    caller : Principal,
    isController : Bool,
    depositId : Nat,
  ) : Step {
    if (caller.isAnonymous()) { #err(#anonymous) } else if (not isController) {
      #err(#notController);
    } else {
      switch (escrow.deposits.get(depositId)) {
        case null { #err(#notFound) };
        case (?deposit) {
          if (deposit.processing) { #err(#inProgress) } else {
            switch (deposit.status) {
              case (#credited(blockIndex)) { #done({ depositId = deposit.id; blockIndex }) };
              case (#unresolved) { #execute({ depositId = deposit.id; ticket = deposit.attempt }) };
              case (_) { #err(#rejected) };
            };
          };
        };
      };
    };
  };

  public func freezeFee(
    escrow : Types.EscrowState,
    depositId : Nat,
    ticket : Nat,
    fee : Nat,
  ) : { #ok : Nat; #stale : Types.DepositResult } {
    switch (current(escrow, depositId, ticket)) {
      case (#stale(result)) { #stale(result) };
      case (#ready(deposit)) {
        switch (deposit.fee) {
          case (?frozen) { #ok(frozen) };
          case null {
            ignore escrow.deposits.replace(depositId, { deposit with fee = ?fee });
            #ok(fee);
          };
        };
      };
    };
  };

  // Local checks apply only before any transfer has been sent.
  public func allowanceProblem(allowance : Allowance, needed : Nat, now : Nat64) : ?Types.DepositRejection {
    switch (allowance.expires_at) {
      case null { ?#allowanceMissingExpiry };
      case (?expiresAt) {
        if (expiresAt <= now) { ?#allowanceExpired } else if (allowance.allowance < needed) {
          ?#insufficientAllowance({ allowance = allowance.allowance });
        } else { null };
      };
    };
  };

  public func rejectLocal(
    escrow : Types.EscrowState,
    depositId : Nat,
    ticket : Nat,
    reason : Types.DepositRejection,
  ) : Types.DepositResult {
    switch (current(escrow, depositId, ticket)) {
      case (#stale(result)) { result };
      case (#ready(deposit)) {
        if (deposit.transferSends > 0) { markUnresolved(escrow, deposit) } else {
          reject(escrow, deposit, reason);
        };
      };
    };
  };

  public func noteTransferSend(
    escrow : Types.EscrowState,
    depositId : Nat,
    ticket : Nat,
  ) : Bool {
    switch (current(escrow, depositId, ticket)) {
      case (#stale(_)) { false };
      case (#ready(deposit)) {
        if (deposit.fee == null) { false } else {
          ignore escrow.deposits.replace(
            depositId,
            { deposit with transferSends = deposit.transferSends + 1 },
          );
          true;
        };
      };
    };
  };

  public func noteCallLost(
    escrow : Types.EscrowState,
    depositId : Nat,
    ticket : Nat,
  ) : Types.DepositResult {
    switch (current(escrow, depositId, ticket)) {
      case (#stale(result)) { result };
      case (#ready(deposit)) { markUnresolved(escrow, deposit) };
    };
  };

  public func applyTransfer(
    escrow : Types.EscrowState,
    depositId : Nat,
    ticket : Nat,
    result : TransferFromResult,
  ) : Types.DepositResult {
    switch (current(escrow, depositId, ticket)) {
      case (#stale(view)) { view };
      case (#ready(deposit)) {
        switch (deposit.status) {
          case (#credited(blockIndex)) { #ok({ depositId; blockIndex }) };
          case (#rejected(reason)) { #err(rejectionError(reason)) };
          case (_) { classify(escrow, deposit, result) };
        };
      };
    };
  };

  // Credits only when every frozen field matches this one block. Any gap changes nothing.
  public func completeReconcile(
    escrow : Types.EscrowState,
    self : Principal,
    depositId : Nat,
    blockIndex : Nat,
    block : Icrc3.Value,
    operator : Principal,
    now : Int,
  ) : Types.DepositResult {
    switch (escrow.deposits.get(depositId)) {
      case null { #err(#notFound) };
      case (?deposit) {
        if (deposit.processing) { #err(#inProgress) } else {
          switch (deposit.status) {
            case (#credited(existing)) { #ok({ depositId; blockIndex = existing }) };
            case (#unresolved) {
              switch (verified(self, deposit, block)) {
                case false { #err(#unresolved) };
                case true { credit(escrow, deposit, blockIndex, ?{ by = operator; at = now }) };
              };
            };
            case (_) { #err(#rejected) };
          };
        };
      };
    };
  };

  func verified(self : Principal, deposit : Types.Deposit, block : Icrc3.Value) : Bool {
    switch (deposit.fee, Subaccount.derive(deposit.projectId)) {
      case (?fee, #ok(destination)) {
        Icrc3.matches(
          block,
          {
            self;
            payer = deposit.payer;
            destinationSubaccount = destination;
            amount = deposit.amount;
            fee;
            memo = deposit.memo;
            createdAtTime = deposit.createdAtTime.toNat();
          },
        );
      };
      case (_) { false };
    };
  };

  func classify(
    escrow : Types.EscrowState,
    deposit : Types.Deposit,
    result : TransferFromResult,
  ) : Types.DepositResult {
    switch (result) {
      case (#Ok(blockIndex)) { credit(escrow, deposit, blockIndex, null) };
      case (#Err(#Duplicate({ duplicate_of }))) { credit(escrow, deposit, duplicate_of, null) };
      case (#Err(#TemporarilyUnavailable)) { markUnresolved(escrow, deposit) };
      case (#Err(#TooOld)) {
        if (deposit.transferSends <= 1) { reject(escrow, deposit, #tooOld) } else {
          markUnresolved(escrow, deposit);
        };
      };
      case (#Err(#BadFee({ expected_fee }))) {
        reject(escrow, deposit, #badFee({ expectedFee = expected_fee }));
      };
      case (#Err(#InsufficientFunds({ balance }))) {
        reject(escrow, deposit, #insufficientFunds({ balance }));
      };
      case (#Err(#InsufficientAllowance({ allowance }))) {
        reject(escrow, deposit, #insufficientAllowance({ allowance }));
      };
      case (#Err(#CreatedInFuture({ ledger_time }))) {
        reject(escrow, deposit, #createdInFuture({ ledgerTime = ledger_time }));
      };
      case (#Err(#BadBurn({ min_burn_amount }))) {
        reject(escrow, deposit, #badBurn({ minBurn = min_burn_amount }));
      };
      case (#Err(#GenericError({ error_code; message }))) {
        reject(escrow, deposit, #generic({ code = error_code; message }));
      };
    };
  };

  func credit(
    escrow : Types.EscrowState,
    deposit : Types.Deposit,
    blockIndex : Nat,
    reconciliation : ?{ by : Principal; at : Int },
  ) : Types.DepositResult {
    switch (deposit.status) {
      case (#credited(existing)) { #ok({ depositId = deposit.id; blockIndex = existing }) };
      case (_) {
        switch (escrow.blockCredit.get(blockIndex)) {
          case (?ownerId) {
            if (ownerId == deposit.id) {
              storeCredit(escrow, deposit, blockIndex, reconciliation, false);
            } else {
              ignore escrow.deposits.replace(
                deposit.id,
                { deposit with status = #unresolved; processing = false },
              );
              #err(#unresolved);
            };
          };
          case null {
            escrow.blockCredit.add(blockIndex, deposit.id);
            storeCredit(escrow, deposit, blockIndex, reconciliation, true);
          };
        };
      };
    };
  };

  func storeCredit(
    escrow : Types.EscrowState,
    deposit : Types.Deposit,
    blockIndex : Nat,
    reconciliation : ?{ by : Principal; at : Int },
    addAmount : Bool,
  ) : Types.DepositResult {
    if (addAmount) {
      switch (escrow.projectCredit.get(deposit.projectId)) {
        case null { escrow.projectCredit.add(deposit.projectId, deposit.amount) };
        case (?current) { ignore escrow.projectCredit.replace(deposit.projectId, current + deposit.amount) };
      };
    };
    let recorded = switch (reconciliation) {
      case null {
        {
          deposit with
          status = #credited(blockIndex);
          processing = false;
        }
      };
      case (?record) {
        {
          deposit with
          status = #credited(blockIndex);
          processing = false;
          reconciledBy = ?record.by;
          reconciledBlock = ?blockIndex;
          reconciledAt = ?record.at;
        }
      };
    };
    ignore escrow.deposits.replace(deposit.id, recorded);
    #ok({ depositId = deposit.id; blockIndex });
  };

  func reject(
    escrow : Types.EscrowState,
    deposit : Types.Deposit,
    reason : Types.DepositRejection,
  ) : Types.DepositResult {
    ignore escrow.deposits.replace(
      deposit.id,
      { deposit with status = #rejected(reason); processing = false },
    );
    #err(rejectionError(reason));
  };

  func markUnresolved(escrow : Types.EscrowState, deposit : Types.Deposit) : Types.DepositResult {
    ignore escrow.deposits.replace(
      deposit.id,
      { deposit with status = #unresolved; processing = false },
    );
    #err(#unresolved);
  };

  func claim(escrow : Types.EscrowState, deposit : Types.Deposit, takeover : Bool) : Step {
    switch (deposit.status) {
      case (#credited(blockIndex)) { #done({ depositId = deposit.id; blockIndex }) };
      case (#rejected(reason)) { #err(rejectionError(reason)) };
      case (_) {
        if (deposit.processing and not takeover) { #err(#inProgress) } else {
          let ticket = deposit.attempt + 1;
          ignore escrow.deposits.replace(
            deposit.id,
            { deposit with attempt = ticket; processing = true },
          );
          #execute({ depositId = deposit.id; ticket });
        };
      };
    };
  };

  type Fresh = {
    #ready : Types.Deposit;
    #stale : Types.DepositResult;
  };

  // A late reply whose ticket was replaced must not change the intent.
  func current(escrow : Types.EscrowState, depositId : Nat, ticket : Nat) : Fresh {
    switch (escrow.deposits.get(depositId)) {
      case null { #stale(#err(#notFound)) };
      case (?deposit) {
        if (deposit.attempt != ticket) { #stale(view(deposit)) } else { #ready(deposit) };
      };
    };
  };

  func view(deposit : Types.Deposit) : Types.DepositResult {
    switch (deposit.status) {
      case (#credited(blockIndex)) { #ok({ depositId = deposit.id; blockIndex }) };
      case (#rejected(reason)) { #err(rejectionError(reason)) };
      case (#unresolved) { #err(#unresolved) };
      case (#prepared) {
        if (deposit.processing) { #err(#inProgress) } else { #err(#unresolved) };
      };
    };
  };

  public func rejectionError(reason : Types.DepositRejection) : Types.DepositError {
    switch (reason) {
      case (#badFee(value)) { #badFee(value) };
      case (#insufficientFunds(value)) { #insufficientFunds(value) };
      case (#insufficientAllowance(value)) { #insufficientAllowance(value) };
      case (#createdInFuture(value)) { #createdInFuture(value) };
      case (#tooOld) { #tooOld };
      case (#badBurn(value)) { #badBurn(value) };
      case (#generic(value)) { #ledgerError({ code = value.code; message = value.message }) };
      case (#allowanceExpired) { #allowanceExpired };
      case (#allowanceMissingExpiry) { #allowanceMissingExpiry };
    };
  };

  func eligible(
    directory : Types.DirectoryState,
    registry : Types.RegistryState,
    caller : Principal,
    projectId : Nat,
  ) : { #ok; #err : Types.DepositError } {
    if (caller.isAnonymous()) { #err(#anonymous) } else {
      switch (directory.users.get(caller)) {
        case null { #err(#notCorporate) };
        case (?profile) {
          if (profile.role != #corporate) { #err(#notCorporate) } else {
            switch (registry.projects.get(projectId)) {
              case null { #err(#notFound) };
              case (?project) {
                if (project.creator != caller) { #err(#notOwner) } else if (project.status != #active) {
                  #err(#projectNotOpen);
                } else if (project.approvedProposalId == null) {
                  #err(#proposalNotApproved);
                } else {
                  switch (Subaccount.derive(projectId)) {
                    case (#err) { #err(#invalidProjectId) };
                    case (#ok(_)) { #ok };
                  };
                };
              };
            };
          };
        };
      };
    };
  };

  func payerOwns(
    directory : Types.DirectoryState,
    registry : Types.RegistryState,
    caller : Principal,
    deposit : Types.Deposit,
  ) : Bool {
    if (deposit.payer != caller) { false } else {
      switch (directory.users.get(caller)) {
        case (?profile) {
          if (profile.role != #corporate) { false } else {
            switch (registry.projects.get(deposit.projectId)) {
              case (?project) { project.creator == caller };
              case null { false };
            };
          };
        };
        case null { false };
      };
    };
  };

  func accountFor(self : Principal, projectId : Nat) : ?Types.EscrowAccount {
    switch (Subaccount.derive(projectId)) {
      case (#err) { null };
      case (#ok(subaccount)) { ?{ owner = self; subaccount = ?subaccount } };
    };
  };
};
