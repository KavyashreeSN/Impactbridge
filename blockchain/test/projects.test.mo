import Blob "mo:core/Blob";
import Map "mo:core/Map";
import Nat "mo:core/Nat";
import Nat8 "mo:core/Nat8";
import Principal "mo:core/Principal";
import { test; suite } "mo:test";
import Prim "mo:⛔";
import Auth "../src/backend/lib/Auth";
import Migration "../src/backend/migrations/20261121_173000";
import Projects "../src/backend/lib/Projects";
import Types "../src/backend/types";

func principalNumber(number : Nat) : Principal {
  Prim.principalOfBlob(
    Blob.fromArray([
      Nat8.fromNat(number / 256),
      Nat8.fromNat(number % 256),
      1,
    ])
  );
};

let corporate = Principal.fromText("aaaaa-aa");
let otherCorporate = Principal.fromText("ryjl3-tyaaa-aaaaa-aaaba-cai");
let ngo = Principal.fromText("un4fu-tqaaa-aaaab-qadjq-cai");
let otherNgo = principalNumber(20);
let admin = principalNumber(21);
let createdAt : Int = 1_700_000_000_000_000_000;
let day : Int = 86_400_000_000_000;

func repeatCharacter(count : Nat) : Text {
  var text = "";
  var remaining = count;
  while (remaining > 0) {
    text := text # "a";
    remaining -= 1;
  };
  text;
};

func emptyRegistry() : Types.RegistryState {
  {
    var projects = Map.empty();
    var proposals = Map.empty();
    var proposalByProjectOwner = Map.empty();
    var nextProjectId = 1;
    var nextProposalId = 1;
  };
};

func directoryWith(entries : [(Principal, Text, Types.Role)]) : Types.DirectoryState {
  let directory : Types.DirectoryState = {
    var users = Map.empty();
    var bootstrapped = true;
  };
  for ((principal, displayName, role) in entries.vals()) {
    directory.users.add(principal, { displayName; role });
  };
  directory;
};

func standardDirectory() : Types.DirectoryState {
  directoryWith([
    (corporate, "Acme", #corporate),
    (otherCorporate, "Northwind", #corporate),
    (ngo, "River", #ngo),
    (otherNgo, "Harbor", #ngo),
    (admin, "Installer", #admin),
  ]);
};

func projectInput(goal : Nat, start : Int, end : Int) : Types.ProjectInput {
  {
    title = "School kits";
    description = "Books for one classroom";
    location = "Pune";
    category = #education;
    fundingGoal = goal;
    start;
    end;
  };
};

func proposalInput(amount : Nat, start : Int, end : Int) : Types.ProposalInput {
  {
    title = "Kit delivery";
    description = "Deliver books to the classroom";
    location = "Pune";
    category = #education;
    requestedAmount = amount;
    start;
    end;
  };
};

func expectId(result : Types.ProjectIdResult) : Nat {
  switch (result) {
    case (#ok(id)) { id };
    case (#err(_)) {
      assert false;
      0;
    };
  };
};

func expectOk(result : Types.ProjectOutcome) {
  switch (result) {
    case (#ok) {};
    case (#err(_)) { assert false };
  };
};

func expectProjects(result : Types.ProjectPageResult) : Types.ProjectPage {
  switch (result) {
    case (#ok(page)) { page };
    case (#err(_)) {
      assert false;
      { items = []; next = null };
    };
  };
};

func expectProposals(result : Types.ProposalPageResult) : Types.ProposalPage {
  switch (result) {
    case (#ok(page)) { page };
    case (#err(_)) {
      assert false;
      { items = []; next = null };
    };
  };
};

func create(directory : Types.DirectoryState, registry : Types.RegistryState, caller : Principal) : Nat {
  expectId(
    Projects.createProject(
      directory,
      registry,
      caller,
      projectInput(1_000_000, createdAt, createdAt + day),
      createdAt,
    )
  );
};

func submit(
  directory : Types.DirectoryState,
  registry : Types.RegistryState,
  caller : Principal,
  projectId : Nat,
) : Nat {
  expectId(
    Projects.submitProposal(
      directory,
      registry,
      caller,
      projectId,
      proposalInput(500_000, createdAt, createdAt + day),
      createdAt,
    )
  );
};

suite("project validation and roles", func() {
  test("anonymous callers are rejected on every project update", func() {
    let directory = standardDirectory();
    let registry = emptyRegistry();
    let projectId = create(directory, registry, corporate);
    let proposalId = submit(directory, registry, ngo, projectId);
    let anonymous = Principal.anonymous();
    assert Projects.createProject(directory, registry, anonymous, projectInput(1, createdAt, createdAt + day), createdAt) == #err(#anonymous);
    assert Projects.submitProposal(directory, registry, anonymous, projectId, proposalInput(1, createdAt, createdAt + day), createdAt) == #err(#anonymous);
    assert Projects.approveProposal(registry, anonymous, proposalId, createdAt) == #err(#anonymous);
    assert Projects.rejectProposal(registry, anonymous, proposalId, createdAt) == #err(#anonymous);
    assert Projects.completeProject(registry, anonymous, projectId, createdAt) == #err(#anonymous);
    assert Projects.cancelProject(directory, registry, anonymous, projectId, createdAt) == #err(#anonymous);
  });

  test("the caller role must match the action", func() {
    let directory = standardDirectory();
    let registry = emptyRegistry();
    assert Projects.createProject(directory, registry, ngo, projectInput(1, createdAt, createdAt + day), createdAt) == #err(#notCorporate);
    assert Projects.createProject(directory, registry, principalNumber(40), projectInput(1, createdAt, createdAt + day), createdAt) == #err(#notCorporate);
    let projectId = create(directory, registry, corporate);
    assert Projects.submitProposal(directory, registry, corporate, projectId, proposalInput(1, createdAt, createdAt + day), createdAt) == #err(#notNgo);
    assert Projects.submitProposal(directory, registry, principalNumber(41), projectId, proposalInput(1, createdAt, createdAt + day), createdAt) == #err(#notNgo);
  });

  test("text, funding, and duration limits are retained", func() {
    let directory = standardDirectory();
    let registry = emptyRegistry();
    let valid = projectInput(Projects.maxFunding, createdAt, createdAt + Projects.maxDuration);
    assert Projects.createProject(directory, registry, corporate, valid, createdAt) == #ok(1);
    assert Projects.createProject(directory, registry, corporate, { valid with title = "" }, createdAt) == #err(#invalidTitle);
    assert Projects.createProject(directory, registry, corporate, { valid with title = "   " }, createdAt) == #err(#invalidTitle);
    assert Projects.createProject(directory, registry, corporate, { valid with title = repeatCharacter(121) }, createdAt) == #err(#invalidTitle);
    assert Projects.createProject(directory, registry, corporate, { valid with title = repeatCharacter(120) }, createdAt) == #ok(2);
    assert Projects.createProject(directory, registry, corporate, { valid with description = repeatCharacter(2001) }, createdAt) == #err(#invalidDescription);
    assert Projects.createProject(directory, registry, corporate, { valid with description = repeatCharacter(2000) }, createdAt) == #ok(3);
    assert Projects.createProject(directory, registry, corporate, { valid with location = "" }, createdAt) == #err(#invalidLocation);
    assert Projects.createProject(directory, registry, corporate, { valid with location = repeatCharacter(121) }, createdAt) == #err(#invalidLocation);
    assert Projects.createProject(directory, registry, corporate, { valid with fundingGoal = 0 }, createdAt) == #err(#invalidAmount);
    assert Projects.createProject(directory, registry, corporate, { valid with fundingGoal = Projects.maxFunding + 1 }, createdAt) == #err(#invalidAmount);
    assert Projects.createProject(directory, registry, corporate, { valid with start = -1 }, createdAt) == #err(#invalidDuration);
    assert Projects.createProject(directory, registry, corporate, { valid with end = createdAt }, createdAt) == #err(#invalidDuration);
    assert Projects.createProject(directory, registry, corporate, { valid with end = createdAt + Projects.maxDuration + 1 }, createdAt) == #err(#invalidDuration);

    let open = create(directory, registry, corporate);
    assert Projects.submitProposal(directory, registry, ngo, open, proposalInput(0, createdAt, createdAt + day), createdAt) == #err(#invalidAmount);
    assert Projects.submitProposal(directory, registry, ngo, open, proposalInput(1_000_001, createdAt, createdAt + day), createdAt) == #err(#invalidAmount);
    assert Projects.submitProposal(directory, registry, ngo, open, proposalInput(1_000_000, createdAt, createdAt + day), createdAt) == #ok(1);
  });
});

suite("one proposal and one approval", func() {
  test("the NGO caller can submit only one proposal to a project", func() {
    let directory = standardDirectory();
    let registry = emptyRegistry();
    let first = create(directory, registry, corporate);
    let second = create(directory, registry, corporate);
    let proposalId = submit(directory, registry, ngo, first);
    assert Projects.submitProposal(directory, registry, ngo, first, proposalInput(10, createdAt, createdAt + day), createdAt) == #err(#duplicateProposal);
    assert submit(directory, registry, ngo, second) != proposalId;
    assert submit(directory, registry, otherNgo, first) != proposalId;
    expectOk(Projects.rejectProposal(registry, corporate, proposalId, createdAt + 1));
    assert Projects.submitProposal(directory, registry, ngo, first, proposalInput(10, createdAt, createdAt + day), createdAt) == #err(#duplicateProposal);
  });

  test("only one proposal can be approved and approval does not change amounts", func() {
    let directory = standardDirectory();
    let registry = emptyRegistry();
    let projectId = create(directory, registry, corporate);
    let first = submit(directory, registry, ngo, projectId);
    let second = submit(directory, registry, otherNgo, projectId);
    let decidedAt = createdAt + 5_000;
    expectOk(Projects.approveProposal(registry, corporate, first, decidedAt));
    assert Projects.approveProposal(registry, corporate, second, decidedAt + 1) == #err(#proposalAlreadyApproved);
    assert Projects.approveProposal(registry, otherCorporate, second, decidedAt) == #err(#notOwner);
    assert Projects.approveProposal(registry, admin, second, decidedAt) == #err(#notOwner);

    switch (Projects.getProposal(registry, first)) {
      case (?proposal) {
        assert proposal.status == #approved;
        assert proposal.requestedAmount == 500_000;
        assert proposal.createdAt == createdAt;
        assert proposal.decision == ?{ by = corporate; at = decidedAt; outcome = #approved };
      };
      case null { assert false };
    };
    switch (Projects.getProject(registry, projectId)) {
      case (?project) {
        assert project.approvedProposalId == ?first;
        assert project.fundingGoal == 1_000_000;
        assert project.createdAt == createdAt;
        assert project.updatedAt == decidedAt;
        assert project.status == #active;
      };
      case null { assert false };
    };
    switch (Projects.getProposal(registry, second)) {
      case (?proposal) { assert proposal.status == #proposed; assert proposal.decision == null };
      case null { assert false };
    };

    let rejectedAt = decidedAt + 9;
    expectOk(Projects.rejectProposal(registry, corporate, second, rejectedAt));
    switch (Projects.getProposal(registry, second)) {
      case (?proposal) {
        assert proposal.status == #rejected;
        assert proposal.decision == ?{ by = corporate; at = rejectedAt; outcome = #rejected };
      };
      case null { assert false };
    };
    assert Projects.approveProposal(registry, corporate, second, rejectedAt) == #err(#invalidTransition);
    assert Projects.rejectProposal(registry, corporate, first, rejectedAt) == #err(#invalidTransition);
  });
});

suite("timestamps and transitions", func() {
  test("completion and cancellation record their own timestamps", func() {
    let directory = standardDirectory();
    let registry = emptyRegistry();
    let completedId = create(directory, registry, corporate);
    let cancelledId = create(directory, registry, corporate);
    let creatorCancelledId = create(directory, registry, corporate);
    let proposalId = submit(directory, registry, ngo, completedId);
    let completedAt = createdAt + 10;
    let cancelledAt = createdAt + 20;
    expectOk(Projects.completeProject(registry, corporate, completedId, completedAt));
    assert Projects.completeProject(registry, admin, cancelledId, completedAt) == #err(#notOwner);
    assert Projects.completeProject(registry, otherCorporate, cancelledId, completedAt) == #err(#notOwner);
    assert Projects.cancelProject(directory, registry, otherCorporate, cancelledId, cancelledAt) == #err(#notOwner);
    expectOk(Projects.cancelProject(directory, registry, admin, cancelledId, cancelledAt));
    expectOk(Projects.cancelProject(directory, registry, corporate, creatorCancelledId, cancelledAt));

    switch (Projects.getProject(registry, completedId)) {
      case (?project) {
        assert project.status == #completed;
        assert project.createdAt == createdAt;
        assert project.updatedAt == completedAt;
        assert project.completedAt == ?completedAt;
        assert project.cancelledAt == null;
      };
      case null { assert false };
    };
    switch (Projects.getProject(registry, cancelledId)) {
      case (?project) {
        assert project.status == #cancelled;
        assert project.updatedAt == cancelledAt;
        assert project.cancelledAt == ?cancelledAt;
        assert project.completedAt == null;
      };
      case null { assert false };
    };

    assert Projects.completeProject(registry, corporate, completedId, completedAt + 1) == #err(#invalidTransition);
    assert Projects.cancelProject(directory, registry, corporate, completedId, completedAt + 1) == #err(#invalidTransition);
    assert Projects.completeProject(registry, corporate, cancelledId, cancelledAt + 1) == #err(#invalidTransition);
    assert Projects.cancelProject(directory, registry, otherCorporate, cancelledId, cancelledAt) == #err(#invalidTransition);
    assert Projects.submitProposal(directory, registry, ngo, cancelledId, proposalInput(1, createdAt, createdAt + day), createdAt) == #err(#projectNotOpen);
    assert Projects.approveProposal(registry, corporate, proposalId, completedAt) == #err(#projectNotOpen);
  });
});

suite("retrieval and exclusive cursor pagination", func() {
  test("proposals can be read by id, project, NGO, and approval", func() {
    let directory = standardDirectory();
    let registry = emptyRegistry();
    let firstProject = create(directory, registry, corporate);
    let secondProject = create(directory, registry, otherCorporate);
    let first = submit(directory, registry, ngo, firstProject);
    let second = submit(directory, registry, ngo, secondProject);
    let third = submit(directory, registry, otherNgo, firstProject);
    expectOk(Projects.approveProposal(registry, corporate, first, createdAt + 1));
    expectOk(Projects.approveProposal(registry, otherCorporate, second, createdAt + 2));

    assert Projects.getProject(registry, 99) == null;
    assert Projects.getProposal(registry, 99) == null;
    switch (Projects.getProposal(registry, first)) {
      case (?proposal) { assert proposal.owner == ngo; assert proposal.projectId == firstProject };
      case null { assert false };
    };

    let byProject = expectProposals(Projects.listProposalsByProject(registry, firstProject, null, 20));
    assert byProject.items.size() == 2;
    assert byProject.items[0].id == first;
    assert byProject.items[1].id == third;
    assert Projects.listProposalsByProject(registry, 99, null, 20) == #err(#notFound);

    let byNgo = expectProposals(Projects.listProposalsByNgo(registry, ngo, null, 20));
    assert byNgo.items.size() == 2;
    assert byNgo.items[0].id == first;
    assert byNgo.items[1].id == second;

    let approved = expectProposals(Projects.listApprovedProposals(registry, null, 20));
    assert approved.items.size() == 2;
    assert approved.items[0].status == #approved;
    assert approved.items[1].status == #approved;
  });

  test("pages follow ascending ids without skips or duplicates", func() {
    let directory = standardDirectory();
    let registry = emptyRegistry();
    let first = create(directory, registry, corporate);
    let middle = create(directory, registry, otherCorporate);
    let last = create(directory, registry, corporate);
    assert first == 1 and middle == 2 and last == 3;

    let firstPage = expectProjects(Projects.listProjects(registry, null, 2));
    assert firstPage.items.size() == 2;
    assert firstPage.items[0].id == 1;
    assert firstPage.items[1].id == 2;
    assert firstPage.next == ?2;
    let repeated = expectProjects(Projects.listProjects(registry, null, 2));
    assert repeated.items[0].id == firstPage.items[0].id;
    assert repeated.items[1].id == firstPage.items[1].id;

    let secondPage = expectProjects(Projects.listProjects(registry, firstPage.next, 2));
    assert secondPage.items.size() == 1;
    assert secondPage.items[0].id == 3;
    assert secondPage.next == null;

    let excluded = expectProjects(Projects.listProjects(registry, ?1, 20));
    assert excluded.items.size() == 2;
    assert excluded.items[0].id == 2;
    assert excluded.items[1].id == 3;

    let owned = expectProjects(Projects.listProjectsByCorporate(registry, corporate, null, 1));
    assert owned.items.size() == 1;
    assert owned.items[0].id == 1;
    assert owned.next == ?1;
    let ownedNext = expectProjects(Projects.listProjectsByCorporate(registry, corporate, owned.next, 1));
    assert ownedNext.items.size() == 1;
    assert ownedNext.items[0].id == 3;
    assert ownedNext.next == null;

    assert Projects.listProjects(registry, null, 0) == #err(#invalidPage);
    assert Projects.listProjects(registry, null, 21) == #err(#invalidPage);
    let pastEnd = expectProjects(Projects.listProjects(registry, ?3, 20));
    assert pastEnd.items.size() == 0;
    assert pastEnd.next == null;

    let proposalA = submit(directory, registry, ngo, first);
    let proposalB = submit(directory, registry, ngo, last);
    expectOk(Projects.approveProposal(registry, corporate, proposalA, createdAt + 1));
    expectOk(Projects.approveProposal(registry, corporate, proposalB, createdAt + 2));
    let approvedPage = expectProposals(Projects.listApprovedProposals(registry, null, 1));
    assert approvedPage.items[0].id == proposalA;
    assert approvedPage.next == ?proposalA;
    let approvedRest = expectProposals(Projects.listApprovedProposals(registry, approvedPage.next, 1));
    assert approvedRest.items[0].id == proposalB;
    assert approvedRest.next == null;
  });
});

suite("storage caps", func() {
  test("a corporate can register at most 100 projects", func() {
    let directory = standardDirectory();
    let registry = emptyRegistry();
    var created = 0;
    while (created < Projects.maxProjectsPerCorporate) {
      assert create(directory, registry, corporate) > 0;
      created += 1;
    };
    assert Projects.createProject(directory, registry, corporate, projectInput(1, createdAt, createdAt + day), createdAt) == #err(#limitReached);
    assert create(directory, registry, otherCorporate) == 101;
  });

  test("proposal caps are enforced per project and per NGO", func() {
    let directory = standardDirectory();
    let registry = emptyRegistry();
    let projectId = create(directory, registry, corporate);
    var index = 0;
    while (index < Projects.maxProposalsPerProject) {
      let member = principalNumber(index + 1);
      directory.users.add(member, { displayName = "NGO"; role = #ngo });
      assert submit(directory, registry, member, projectId) > 0;
      index += 1;
    };
    let extra = principalNumber(10_000);
    directory.users.add(extra, { displayName = "Extra"; role = #ngo });
    assert Projects.submitProposal(directory, registry, extra, projectId, proposalInput(1, createdAt, createdAt + day), createdAt) == #err(#limitReached);

    let secondRegistry = emptyRegistry();
    var projectCount = 0;
    while (projectCount < Projects.maxProjectsPerCorporate) {
      assert create(directory, secondRegistry, corporate) > 0;
      projectCount += 1;
    };
    var submitted = 0;
    while (submitted < Projects.maxProposalsPerNgo) {
      assert submit(directory, secondRegistry, ngo, submitted + 1) > 0;
      submitted += 1;
    };
    let overflow = create(directory, secondRegistry, otherCorporate);
    assert Projects.submitProposal(directory, secondRegistry, ngo, overflow, proposalInput(1, createdAt, createdAt + day), createdAt) == #err(#limitReached);
    assert submit(directory, secondRegistry, otherNgo, overflow) > 0;
  });
});

suite("migration", func() {
  test("the registry migration keeps the ping count and the directory", func() {
    let users = Map.empty<Principal, Types.Profile>();
    users.add(corporate, { displayName = "Acme"; role = #corporate });
    let migrated = Migration.migration({
      foundation = { var pingCount = 4 };
      directory = {
        var users = users;
        var bootstrapped = true;
      };
    });
    assert migrated.foundation.pingCount == 4;
    assert migrated.directory.bootstrapped == true;
    assert migrated.registry.nextProjectId == 1;
    assert migrated.registry.nextProposalId == 1;
    switch (migrated.directory.users.get(corporate)) {
      case (?profile) {
        assert profile.displayName == "Acme";
        assert profile.role == #corporate;
      };
      case null { assert false };
    };
    assert migrated.registry.projects.get(1) == null;
    let _preserved = Auth.roleOf(
      {
        var users = migrated.directory.users;
        var bootstrapped = migrated.directory.bootstrapped;
      },
      corporate,
    );
    assert _preserved == ?#corporate;
  });
});
