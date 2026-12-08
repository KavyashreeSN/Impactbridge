import Map "mo:core/Map";
import Principal "mo:core/Principal";
import { test; suite } "mo:test";
import Auth "../src/backend/lib/Auth";
import Types "../src/backend/types";

func repeatCharacter(count : Nat) : Text {
  var text = "";
  var remaining = count;
  while (remaining > 0) {
    text := text # "a";
    remaining -= 1;
  };
  text;
};

func emptyDirectory() : Types.DirectoryState {
  {
    var users = Map.empty<Principal, Types.Profile>();
    var bootstrapped = false;
  };
};

suite("authentication", func() {
  test("anonymous principal is rejected", func() {
    assert Auth.authenticate(Principal.anonymous()) == #err(#anonymous);
  });

  test("a non-anonymous principal is authenticated", func() {
    assert Auth.authenticate(Principal.fromText("aaaaa-aa")) == #ok(());
  });

  test("blank and oversized display names are rejected", func() {
    assert Auth.validateDisplayName("") == #err(#invalidDisplayName);
    assert Auth.validateDisplayName("   ") == #err(#invalidDisplayName);
    assert Auth.validateDisplayName(repeatCharacter(81)) == #err(#invalidDisplayName);
    assert Auth.validateDisplayName("Acme") == #ok(());
    assert Auth.validateDisplayName(repeatCharacter(80)) == #ok(());
  });
});

suite("registration and roles", func() {
  test("anonymous callers cannot register", func() {
    let directory = emptyDirectory();
    let anonymous = Principal.anonymous();
    assert Auth.register(directory, anonymous, "Anon", #corporate) == #err(#anonymous);
    assert Auth.roleOf(directory, anonymous) == null;
  });

  test("self-registration stores Corporate or NGO and cannot grant Admin", func() {
    let directory = emptyDirectory();
    let company = Principal.fromText("aaaaa-aa");
    let organisation = Principal.fromText("ryjl3-tyaaa-aaaaa-aaaba-cai");
    assert Auth.register(directory, company, "Acme", #corporate) == #ok(());
    assert Auth.roleOf(directory, company) == ?#corporate;
    assert Auth.register(directory, organisation, "Northwind", #ngo) == #ok(());
    assert Auth.roleOf(directory, organisation) == ?#ngo;
    assert Auth.register(directory, company, "Acme", #ngo) == #err(#alreadyRegistered);
    assert Auth.assignRole(directory, company, company, #admin) == #err(#notAdmin);
  });

  test("only an admin can change roles, and the last admin remains", func() {
    let directory = emptyDirectory();
    let admin = Principal.fromText("aaaaa-aa");
    let company = Principal.fromText("ryjl3-tyaaa-aaaaa-aaaba-cai");
    assert Auth.installInitialAdmin(directory, admin, "Installer") == #ok(());
    assert Auth.roleOf(directory, admin) == ?#admin;
    assert Auth.register(directory, company, "Northwind", #ngo) == #ok(());
    assert Auth.assignRole(directory, company, admin, #corporate) == #err(#notAdmin);
    assert Auth.assignRole(directory, admin, company, #corporate) == #ok(());
    assert Auth.assignRole(directory, admin, admin, #corporate) == #err(#lastAdmin);
    assert Auth.assignRole(directory, admin, company, #admin) == #ok(());
    assert Auth.assignRole(directory, admin, admin, #corporate) == #ok(());
    assert Auth.roleOf(directory, admin) == ?#corporate;
    assert Auth.roleOf(directory, company) == ?#admin;
    let missing = Principal.fromText("un4fu-tqaaa-aaaab-qadjq-cai");
    assert Auth.assignRole(directory, company, missing, #ngo) == #err(#unknownUser);
    assert Auth.assignRole(directory, company, Principal.anonymous(), #ngo) == #err(#anonymous);
  });

  test("profile reads return the caller principal", func() {
    let directory = emptyDirectory();
    let company = Principal.fromText("aaaaa-aa");
    assert Auth.profileView(directory, company) == null;
    ignore Auth.register(directory, company, "Acme", #corporate);
    switch (Auth.profileView(directory, company)) {
      case (?profile) {
        assert profile.principal == company;
        assert profile.displayName == "Acme";
        assert profile.role == #corporate;
      };
      case null { assert false };
    };
  });
});
