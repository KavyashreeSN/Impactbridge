import Map "mo:core/Map";
import Principal "mo:core/Principal";
import Text "mo:core/Text";
import Types "../types";

// Authorization rules. Every caller value is supplied by the canister from the
// IC message, never from a method argument that a browser chose.
module {
  public let maxDisplayName : Nat = 80;

  public func authenticate(caller : Principal) : Types.Outcome {
    if (caller.isAnonymous()) { #err(#anonymous) } else { #ok(()) };
  };

  public func validateDisplayName(displayName : Text) : Types.Outcome {
    let length = displayName.size();
    if (length == 0 or length > maxDisplayName or not hasVisibleCharacter(displayName)) {
      #err(#invalidDisplayName)
    } else {
      #ok(())
    };
  };

  public func register(
    directory : Types.DirectoryState,
    caller : Principal,
    displayName : Text,
    role : Types.RegistrantRole,
  ) : Types.Outcome {
    switch (authenticate(caller)) {
      case (#err(error)) { #err(error) };
      case (#ok) {
        switch (validateDisplayName(displayName)) {
          case (#err(error)) { #err(error) };
          case (#ok) {
            switch (directory.users.get(caller)) {
              case (?_) { #err(#alreadyRegistered) };
              case null {
                directory.users.add(caller, {
                  displayName;
                  role = registrantRole(role);
                });
                #ok(());
              };
            };
          };
        };
      };
    };
  };

  // Used only after the canister has checked that `caller` is a non-anonymous controller
  // and that no admin has been installed yet. The role is fixed to admin.
  public func installInitialAdmin(
    directory : Types.DirectoryState,
    caller : Principal,
    displayName : Text,
  ) : Types.Outcome {
    switch (validateDisplayName(displayName)) {
      case (#err(error)) { #err(error) };
      case (#ok) {
        let profile : Types.Profile = { displayName; role = #admin };
        switch (directory.users.get(caller)) {
          case null { directory.users.add(caller, profile) };
          case (?_) { ignore directory.users.replace(caller, profile) };
        };
        directory.bootstrapped := true;
        #ok(());
      };
    };
  };

  public func assignRole(
    directory : Types.DirectoryState,
    caller : Principal,
    user : Principal,
    role : Types.Role,
  ) : Types.Outcome {
    switch (authenticate(caller)) {
      case (#err(error)) { #err(error) };
      case (#ok) {
        if (user.isAnonymous()) { #err(#anonymous) }
        else {
          switch (directory.users.get(caller)) {
            case null { #err(#notAdmin) };
            case (?callerProfile) {
              if (callerProfile.role != #admin) { #err(#notAdmin) }
              else {
                switch (directory.users.get(user)) {
                  case null { #err(#unknownUser) };
                  case (?profile) {
                    if (profile.role == #admin and role != #admin and adminCount(directory) == 1) {
                      #err(#lastAdmin)
                    } else {
                      ignore directory.users.replace(user, {
                        displayName = profile.displayName;
                        role;
                      });
                      #ok(());
                    };
                  };
                };
              };
            };
          };
        };
      };
    };
  };

  public func profileView(directory : Types.DirectoryState, caller : Principal) : ?Types.ProfileView {
    switch (directory.users.get(caller)) {
      case null { null };
      case (?profile) {
        ?{
          principal = caller;
          displayName = profile.displayName;
          role = profile.role;
        };
      };
    };
  };

  public func roleOf(directory : Types.DirectoryState, caller : Principal) : ?Types.Role {
    switch (directory.users.get(caller)) {
      case null { null };
      case (?profile) { ?profile.role };
    };
  };

  func registrantRole(role : Types.RegistrantRole) : Types.Role {
    switch (role) {
      case (#corporate) { #corporate };
      case (#ngo) { #ngo };
    };
  };

  func adminCount(directory : Types.DirectoryState) : Nat {
    directory.users.foldLeft(
      0,
      func(count, _user, profile) {
        if (profile.role == #admin) { count + 1 } else { count };
      },
    );
  };

  func hasVisibleCharacter(displayName : Text) : Bool {
    for (character in displayName.toIter()) {
      if (character != ' ' and character != '\t' and character != '\n' and character != '\r') {
        return true;
      };
    };
    false;
  };
};
