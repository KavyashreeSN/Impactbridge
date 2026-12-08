// Adds the user directory to the Phase 1 canister.
// The previous stable field is the ping counter only.
import Map "mo:core/Map";
import Principal "mo:core/Principal";

module {
  type Profile = {
    displayName : Text;
    role : { #corporate; #ngo; #admin };
  };
  type OldActor = {
    foundation : { var pingCount : Nat };
  };
  type NewActor = {
    foundation : { var pingCount : Nat };
    directory : {
      var users : Map.Map<Principal, Profile>;
      var bootstrapped : Bool;
    };
  };

  public func migration(old : OldActor) : NewActor {
    {
      foundation = { var pingCount = old.foundation.pingCount };
      directory = {
        var users = Map.empty();
        var bootstrapped = false;
      };
    };
  };
};
