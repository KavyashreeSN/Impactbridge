import Principal "mo:core/Principal";
import AuthLib "../lib/Auth";
import Types "../types";

// Role API. `directory` is owned by the actor.
// The caller is the principal on the IC message. Internet Identity establishes
// that principal in the client; this mixin never accepts it as an argument.
mixin (directory : Types.DirectoryState) {
  public query ({ caller }) func getCaller() : async Principal {
    caller
  };

  public query ({ caller }) func getMyProfile() : async ?Types.ProfileView {
    AuthLib.profileView(directory, caller)
  };

  public query ({ caller }) func getMyRole() : async ?Types.Role {
    AuthLib.roleOf(directory, caller)
  };

  // Self-service registration. The requested role cannot be Admin.
  public shared ({ caller }) func register(displayName : Text, role : Types.RegistrantRole) : async Types.Outcome {
    AuthLib.register(directory, caller, displayName, role)
  };

  // One-time installer step. The controller does not choose a role; the only
  // outcome is an Admin profile for that controller.
  public shared ({ caller }) func bootstrapAdmin(displayName : Text) : async Types.Outcome {
    switch (AuthLib.authenticate(caller)) {
      case (#err(error)) { #err(error) };
      case (#ok) {
        if (not caller.isController()) { #err(#notController) }
        else if (directory.bootstrapped) { #err(#adminAlreadyBootstrapped) }
        else { AuthLib.installInitialAdmin(directory, caller, displayName) };
      };
    };
  };

  // `user` is the account being changed. The admin is `caller`.
  public shared ({ caller }) func assignRole(user : Principal, role : Types.Role) : async Types.Outcome {
    AuthLib.assignRole(directory, caller, user, role)
  };
};
