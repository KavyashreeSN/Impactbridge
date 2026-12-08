import Blob "mo:core/Blob";
import Nat64 "mo:core/Nat64";
import Principal "mo:core/Principal";
import Subaccount "Subaccount";

// Reads an ICRC-3 block. Reconciliation accepts only a 2xfer whose spender
// is this canister's default account and whose transfer fields match the intent.
module {
  public type Value = {
    #Blob : Blob;
    #Text : Text;
    #Nat : Nat;
    #Nat64 : Nat64;
    #Int : Int;
    #Array : [Value];
    #Map : [(Text, Value)];
  };

  public type Block = { id : Nat; block : Value };

  public type Expectation = {
    self : Principal;
    payer : Principal;
    destinationSubaccount : Blob;
    amount : Nat;
    fee : Nat;
    memo : Blob;
    createdAtTime : Nat;
  };

  public func matches(block : Value, expected : Expectation) : Bool {
    switch (block) {
      case (#Map(fields)) { matchesMap(fields, expected) };
      case (_) { false };
    };
  };

  func matchesMap(fields : [(Text, Value)], expected : Expectation) : Bool {
    switch (textField(fields, "btype")) {
      case (?"2xfer") {};
      case (_) { return false };
    };
    switch (field(fields, "tx")) {
      case (?#Map(tx)) {
        switch (accountField(tx, "spender")) {
          case (?spender) { if (not isDefaultAccount(spender, expected.self)) { return false } };
          case null { return false };
        };
        switch (accountField(tx, "from")) {
          case (?payer) { if (not isDefaultAccount(payer, expected.payer)) { return false } };
          case null { return false };
        };
        switch (accountField(tx, "to")) {
          case (?destination) {
            if (not isExactSubaccount(destination, expected.self, expected.destinationSubaccount)) {
              return false;
            };
          };
          case null { return false };
        };
        switch (natField(tx, "amt")) {
          case (?amount) { if (amount != expected.amount) { return false } };
          case null { return false };
        };
        switch (feeOf(fields, tx)) {
          case (?fee) { if (fee != expected.fee) { return false } };
          case null { return false };
        };
        switch (blobField(tx, "memo")) {
          case (?memo) { if (memo != expected.memo) { return false } };
          case null { return false };
        };
        switch (natField(tx, "ts")) {
          case (?createdAt) { createdAt == expected.createdAtTime };
          case null { false };
        };
      };
      case (_) { false };
    };
  };

  // The user-supplied fee lives in tx.fee. Otherwise the ledger records its fee on the block.
  func feeOf(fields : [(Text, Value)], tx : [(Text, Value)]) : ?Nat {
    switch (natField(tx, "fee")) {
      case (?fee) { ?fee };
      case null { natField(fields, "fee") };
    };
  };

  public func isDefaultAccount(account : { owner : Blob; subaccount : ?Blob }, principal : Principal) : Bool {
    if (account.owner != principal.toBlob()) { false } else {
      switch (account.subaccount) {
        case null { true };
        case (?subaccount) { subaccount == zeroSubaccount() };
      };
    };
  };

  public func isExactSubaccount(
    account : { owner : Blob; subaccount : ?Blob },
    principal : Principal,
    subaccount : Blob,
  ) : Bool {
    account.owner == principal.toBlob() and account.subaccount == ?subaccount;
  };

  func zeroSubaccount() : Blob {
    Subaccount.zero();
  };

  public type Range = { start : Nat; length : Nat };

  public func canReconcile(standards : [Text], blockTypes : [Text]) : Bool {
    contains(standards, "ICRC-3") and contains(blockTypes, "2xfer");
  };

  public func covers(ranges : [Range], blockIndex : Nat) : Bool {
    for (range in ranges.values()) {
      if (blockIndex >= range.start and blockIndex < range.start + range.length) { return true };
    };
    false;
  };

  func contains(items : [Text], expected : Text) : Bool {
    for (item in items.values()) {
      if (item == expected) { return true };
    };
    false;
  };

  func field(fields : [(Text, Value)], name : Text) : ?Value {
    for ((key, value) in fields.values()) {
      if (key == name) { return ?value };
    };
    null;
  };

  func textField(fields : [(Text, Value)], name : Text) : ?Text {
    switch (field(fields, name)) {
      case (?#Text(text)) { ?text };
      case (_) { null };
    };
  };

  func natField(fields : [(Text, Value)], name : Text) : ?Nat {
    switch (field(fields, name)) {
      case (?#Nat(nat)) { ?nat };
      case (?#Nat64(nat)) { ?nat.toNat() };
      case (_) { null };
    };
  };

  func blobField(fields : [(Text, Value)], name : Text) : ?Blob {
    switch (field(fields, name)) {
      case (?#Blob(blob)) { ?blob };
      case (_) { null };
    };
  };

  func accountField(fields : [(Text, Value)], name : Text) : ?{ owner : Blob; subaccount : ?Blob } {
    switch (field(fields, name)) {
      case (?#Array(items)) {
        if (items.size() == 1) {
          switch (items[0]) {
            case (#Blob(owner)) { ?{ owner; subaccount = null } };
            case (_) { null };
          };
        } else if (items.size() == 2) {
          switch (items[0], items[1]) {
            case (#Blob(owner), #Blob(subaccount)) { ?{ owner; subaccount = ?subaccount } };
            case (_) { null };
          };
        } else { null };
      };
      case (_) { null };
    };
  };
};
