import Blob "mo:core/Blob";
import Nat "mo:core/Nat";
import Order "mo:core/Order";
import Principal "mo:core/Principal";

// Idempotency identity: the same payer, project, and key resume one intent.
module {
  public type Key = {
    payer : Principal;
    projectId : Nat;
    memo : Blob;
  };

  public func compare(left : Key, right : Key) : Order.Order {
    let byPayer = left.payer.compare(right.payer);
    if (byPayer != #equal) { byPayer } else {
      let byProject = Nat.compare(left.projectId, right.projectId);
      if (byProject != #equal) { byProject } else {
        left.memo.compare(right.memo);
      };
    };
  };
};
