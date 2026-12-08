import Nat "mo:core/Nat";
import Order "mo:core/Order";
import Principal "mo:core/Principal";

// Composite key for the one-proposal-per-NGO-per-project index.
module {
  public type Slot = {
    projectId : Nat;
    owner : Principal;
  };

  public func compare(left : Slot, right : Slot) : Order.Order {
    let byProject = Nat.compare(left.projectId, right.projectId);
    if (byProject == #equal) {
      switch (left.owner.compare(right.owner)) {
        case (#less) { #less };
        case (#equal) { #equal };
        case (#greater) { #greater };
      };
    } else {
      byProject;
    };
  };
};
