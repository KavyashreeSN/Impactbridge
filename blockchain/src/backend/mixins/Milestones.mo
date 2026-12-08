import Time "mo:core/Time";
import Nat64 "mo:core/Nat64";
import Nat "mo:core/Nat";
import Map "mo:core/Map";
import Principal "mo:core/Principal";
import MilestonesLib "../lib/Milestones";
import Subaccount "../lib/Subaccount";
import Types "../types";

mixin (
  directory : Types.DirectoryState,
  registry : Types.RegistryState,
  escrow : Types.EscrowState,
  milestones : Types.MilestoneState,
  canister : () -> Principal,
) {

  type Icrc1TransferError = MilestonesLib.Icrc1TransferError;

  type MilestoneLedger = actor {
    icrc1_fee : () -> async Nat;
    icrc1_transfer : shared {
      from_subaccount : ?Blob;
      to : { owner : Principal; subaccount : ?Blob };
      amount : Nat;
      fee : ?Nat;
      memo : ?Blob;
      created_at_time : ?Nat64;
    } -> async {
      #Ok : Nat;
      #Err : Icrc1TransferError;
    };
  };

  public shared ({ caller }) func createMilestone(
    proposalId : Nat,
    title : Text,
    description : Text,
    amount : Nat,
    sequence : Nat,
  ) : async Types.MilestoneIdResult {
    MilestonesLib.create(
      directory,
      registry,
      escrow,
      milestones,
      caller,
      proposalId,
      title,
      description,
      amount,
      sequence,
      Time.now(),
    );
  };

  public shared ({ caller }) func updateMilestone(
    milestoneId : Nat,
    title : Text,
    description : Text,
    amount : Nat,
    sequence : Nat,
  ) : async Types.MilestoneOutcome {
    MilestonesLib.update(
      directory,
      registry,
      milestones,
      caller,
      milestoneId,
      title,
      description,
      amount,
      sequence,
      Time.now(),
    );
  };

  public shared ({ caller }) func deleteMilestone(milestoneId : Nat) : async Types.MilestoneOutcome {
    MilestonesLib.remove(directory, registry, milestones, caller, milestoneId, Time.now());
  };

  public shared ({ caller }) func approveMilestonePlan(
    proposalId : Nat,
    remarks : ?Text,
  ) : async Types.MilestoneOutcome {
    MilestonesLib.approvePlan(directory, registry, milestones, caller, proposalId, remarks, Time.now());
  };

  public shared ({ caller }) func rejectMilestonePlan(
    proposalId : Nat,
    remarks : ?Text,
  ) : async Types.MilestoneOutcome {
    MilestonesLib.rejectPlan(directory, registry, milestones, caller, proposalId, remarks, Time.now());
  };

  public shared ({ caller }) func submitMilestoneEvidence(
    milestoneId : Nat,
    references : [Text],
    details : ?Text,
  ) : async Types.MilestoneOutcome {
    MilestonesLib.submitEvidence(
      directory,
      registry,
      milestones,
      caller,
      milestoneId,
      references,
      details,
      Time.now(),
    );
  };

  public shared ({ caller }) func approveMilestoneEvidence(
    milestoneId : Nat,
    remarks : ?Text,
  ) : async Types.MilestoneOutcome {
    MilestonesLib.decideEvidence(directory, registry, milestones, caller, milestoneId, true, remarks, Time.now());
  };

  public shared ({ caller }) func rejectMilestoneEvidence(
    milestoneId : Nat,
    remarks : ?Text,
  ) : async Types.MilestoneOutcome {
    MilestonesLib.decideEvidence(directory, registry, milestones, caller, milestoneId, false, remarks, Time.now());
  };

  public shared ({ caller }) func releaseMilestone(milestoneId : Nat) : async Types.MilestoneReleaseResult {
    switch (MilestonesLib.beginRelease(directory, registry, escrow, milestones, caller, milestoneId, Time.now())) {
      case (#err(error)) { #err(error) };
      case (#done(view)) { #ok(view) };
      case (#execute(step)) { await sendRelease(step.milestoneId, step.ticket) };
    };
  };

  public shared ({ caller }) func retryMilestoneRelease(milestoneId : Nat) : async Types.MilestoneReleaseResult {
    switch (MilestonesLib.beginRelease(directory, registry, escrow, milestones, caller, milestoneId, Time.now())) {
      case (#err(error)) { #err(error) };
      case (#done(view)) { #ok(view) };
      case (#execute(step)) { await sendRelease(step.milestoneId, step.ticket) };
    };
  };

  public query func getMilestone(milestoneId : Nat) : async ?Types.Milestone {
    MilestonesLib.getMilestone(milestones, milestoneId);
  };

  public query func getMilestoneRelease(milestoneId : Nat) : async ?Types.MilestoneRelease {
    MilestonesLib.getRelease(milestones, milestoneId);
  };

  public query func listMilestonesByProject(
    projectId : Nat,
    cursor : ?Nat,
    limit : Nat,
  ) : async Types.MilestonePageResult {
    MilestonesLib.listByProject(milestones, projectId, cursor, limit);
  };

  public query func listMilestonesByProposal(
    proposalId : Nat,
    cursor : ?Nat,
    limit : Nat,
  ) : async Types.MilestonePageResult {
    MilestonesLib.listByProposal(milestones, proposalId, cursor, limit);
  };

  public query func getTotalAllocatedMilestoneAmount(projectId : Nat) : async Nat {
    MilestonesLib.projectAllocated(milestones, projectId);
  };

  public query func getTotalReleasedMilestoneAmount(projectId : Nat) : async Nat {
    MilestonesLib.released(milestones, projectId);
  };

  public query func getRemainingAvailableEscrow(projectId : Nat) : async Nat {
    MilestonesLib.remainingEscrow(escrow, milestones, projectId);
  };

  func sendRelease(milestoneId : Nat, ticket : Nat) : async Types.MilestoneReleaseResult {
    switch (milestones.releases.get(milestoneId)) {
      case null { #err(#notFound) };
      case (?release) {
        let ledger : MilestoneLedger = actor (release.ledger.toText());
        switch (Subaccount.derive(release.projectId)) {
          case (#err) { #err(#invalidAmount) };
          case (#ok(fromSubaccount)) {
            let fee : Nat = switch (await readFee(ledger)) {
              case (#ok(value)) {
                switch (MilestonesLib.freezeFee(milestones, milestoneId, ticket, value)) {
                  case (#ok(frozen)) { frozen };
                  case (#stale(step)) { return MilestonesLibResult(step) };
                };
              };
              case (#lost) { return MilestonesLib.noteCallLost(milestones, milestoneId, ticket) };
            };
            switch (milestones.milestones.get(milestoneId)) {
              case null { return #err(#notFound) };
              case (?milestone) {
                let gross = switch (checkedAdd(milestone.amount, fee)) {
                  case (?value) { value };
                  case null { return #err(#invalidAmount) };
                };
                if (escrowProjectBalance(release.projectId) < gross) {
                  return MilestonesLib.applyTransfer(
                    escrow,
                    milestones,
                    milestoneId,
                    ticket,
                    #Err(#InsufficientFunds({ balance = escrowProjectBalance(release.projectId) })),
                    Time.now(),
                  );
                };
              };
            };
            if (not MilestonesLib.noteTransferSend(milestones, milestoneId, ticket)) {
              return MilestonesLibResult(#err(#inProgress));
            };
            try {
              let result = await ledger.icrc1_transfer({
                from_subaccount = ?fromSubaccount;
                to = { owner = release.destination; subaccount = null };
                amount = release.amount;
                fee = ?fee;
                memo = ?release.memo;
                created_at_time = ?release.createdAtTime;
              });
              MilestonesLib.applyTransfer(escrow, milestones, milestoneId, ticket, result, Time.now());
            } catch (_) {
              MilestonesLib.noteCallLost(milestones, milestoneId, ticket);
            };
          };
        };
      };
    };
  };

  func readFee(ledger : MilestoneLedger) : async { #ok : Nat; #lost } {
    try { #ok(await ledger.icrc1_fee()) } catch (_) { #lost };
  };

  func escrowProjectBalance(projectId : Nat) : Nat {
    switch (escrow.projectCredit.get(projectId)) { case null { 0 }; case (?amount) { amount } };
  };

  func checkedAdd(a : Nat, b : Nat) : ?Nat {
    let limit : Nat = 1_000_000_000_000_000;
    if (a > limit or b > limit) { null } else if (a + b > limit) { null } else { ?(a + b) };
  };

  func MilestonesLibResult(step : MilestonesLib.ReleaseStep) : Types.MilestoneReleaseResult {
    switch (step) {
      case (#err(error)) { #err(error) };
      case (#done(view)) { #ok(view) };
      case (#execute(_)) { #err(#inProgress) };
    };
  };
};
