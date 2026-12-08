import Types "../types";
import FoundationLib "../lib/Foundation";

// Public API. `foundation` is owned by the actor and passed in so this mixin
// does not declare its own stable state.
mixin (foundation : Types.FoundationState) {
  // Read-only liveness check. Safe to call anonymously.
  public query func health() : async Types.Health {
    FoundationLib.health()
  };

  // Identifies which phase is deployed. Does not expose credentials.
  public query func getMetadata() : async Types.Metadata {
    FoundationLib.metadata()
  };

  public query func getPingCount() : async Nat {
    foundation.pingCount
  };

  // Update call. The increment is kept by the replica across calls.
  public shared func ping() : async Nat {
    foundation.pingCount += 1;
    foundation.pingCount
  };
};
