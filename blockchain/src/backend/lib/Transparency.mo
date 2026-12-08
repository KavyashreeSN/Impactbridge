import List "mo:core/List";
import Map "mo:core/Map";
import Nat "mo:core/Nat";
import Nat64 "mo:core/Nat64";
import Principal "mo:core/Principal";
import Escrow "Escrow";
import Types "../types";

module {
  public let maxPage : Nat = 20;

  public func transactionPage(
    escrow : Types.EscrowState,
    milestones : Types.MilestoneState,
    projectId : Nat,
    cursor : ?Nat,
    limit : Nat,
    transactionType : ?Types.TransactionType,
    transactionStatus : ?Types.TransactionStatus,
  ) : Types.TransactionPageResult {
    if (limit == 0 or limit > maxPage) { return #err(#invalidPage) };
    let offset = switch (cursor) { case null { 0 }; case (?value) { value } };

    let transactions = List.empty<Types.ProjectTransaction>();
    let seenBlocks = List.empty<(Nat, Types.TransactionType)>();

    var depositId = 1;
    while (depositId < escrow.nextDepositId) {
      switch (escrow.deposits.get(depositId)) {
        case (?deposit) {
          if (deposit.projectId == projectId) {
            switch (deposit.status) {
              case (#credited(blockIndex)) {
                if (
                  not blockSeen(seenBlocks, blockIndex)
                  and matchesType(transactionType, #deposit)
                  and matchesStatus(transactionStatus, #confirmed)
                ) {
                  seenBlocks.add((blockIndex, #deposit));
                  transactions.add({
                    id = { transactionType = #deposit; sourceId = deposit.id };
                    projectId;
                    transactionType = #deposit;
                    milestoneId = null;
                    amount = deposit.amount;
                    fee = deposit.fee;
                    blockIndex;
                    timestamp = switch (deposit.reconciledAt) {
                      case (?value) { value };
                      case null { Nat64ToInt(deposit.createdAtTime) };
                    };
                    principal = deposit.payer;
                    status = #confirmed;
                  });
                };
              };
              case (_) {};
            };
          };
        };
        case null {};
      };
      depositId += 1;
    };

    for (release in milestones.releases.values()) {
      if (release.projectId == projectId) {
        switch (release.status) {
          case (#released(blockIndex)) {
            if (
              not blockSeen(seenBlocks, blockIndex)
              and matchesType(transactionType, #release)
              and matchesStatus(transactionStatus, #confirmed)
            ) {
              seenBlocks.add((blockIndex, #release));
              transactions.add({
                id = { transactionType = #release; sourceId = release.milestoneId };
                projectId;
                transactionType = #release;
                milestoneId = ?release.milestoneId;
                amount = release.amount;
                fee = release.fee;
                blockIndex;
                timestamp = switch (release.settledAt) {
                  case (?value) { value };
                  case null { Nat64ToInt(release.createdAtTime) };
                };
                principal = release.destination;
                status = #confirmed;
              });
            };
          };
          case (_) {};
        };
      };
    };

    let sorted = sortNewest(transactions.toArray());
    if (offset > sorted.size()) { return #err(#invalidPage) };
    let endExclusive = offset + limit;
    let safeEnd = if (endExclusive > sorted.size()) { sorted.size() } else { endExclusive };
    let pageItems = List.empty<Types.ProjectTransaction>();
    var index = offset;
    var last : ?Nat = null;
    while (index < safeEnd) {
      pageItems.add(sorted[index]);
      last := ?index;
      index += 1;
    };
    let next = if (safeEnd < sorted.size()) { ?safeEnd } else { null };
    #ok({ items = pageItems.toArray(); next });
  };

  public func transactionDetails(
    escrow : Types.EscrowState,
    milestones : Types.MilestoneState,
    projectId : Nat,
    transactionId : Types.TransactionId,
  ) : Types.ProjectTransactionResult {
    switch (transactionId.transactionType) {
      case (#deposit) {
        switch (escrow.deposits.get(transactionId.sourceId)) {
          case null { #err(#notFound) };
          case (?deposit) {
            if (deposit.projectId != projectId) { #err(#notFound) } else {
              switch (deposit.status) {
                case (#credited(blockIndex)) {
                  #ok({
                    id = transactionId;
                    projectId;
                    transactionType = #deposit;
                    milestoneId = null;
                    amount = deposit.amount;
                    fee = deposit.fee;
                    blockIndex;
                    timestamp = switch (deposit.reconciledAt) { case (?value) { value }; case null { Nat64ToInt(deposit.createdAtTime) } };
                    principal = deposit.payer;
                    status = #confirmed;
                  });
                };
                case (_) { #err(#notFound) };
              };
            };
          };
        };
      };
      case (#release) {
        switch (milestones.releases.get(transactionId.sourceId)) {
          case null { #err(#notFound) };
          case (?release) {
            if (release.projectId != projectId) { #err(#notFound) } else {
              switch (release.status) {
                case (#released(blockIndex)) {
                  #ok({
                    id = transactionId;
                    projectId;
                    transactionType = #release;
                    milestoneId = ?release.milestoneId;
                    amount = release.amount;
                    fee = release.fee;
                    blockIndex;
                    timestamp = switch (release.settledAt) { case (?value) { value }; case null { Nat64ToInt(release.createdAtTime) } };
                    principal = release.destination;
                    status = #confirmed;
                  });
                };
                case (_) { #err(#notFound) };
              };
            };
          };
        };
      };
    };
  };

  public func fundingSummary(
    registry : Types.RegistryState,
    escrow : Types.EscrowState,
    milestones : Types.MilestoneState,
    projectId : Nat,
  ) : ?Types.ProjectFundingSummary {
    switch (registry.projects.get(projectId)) {
      case null { null };
      case (?project) {
        let totalVerified = totalVerifiedDeposits(escrow, projectId);
        let totalAllocation = totalMilestoneAllocation(milestones, projectId);
        let totalReleased = totalReleasedAmount(milestones, projectId);
        let escrowBalance = Escrow.deposited(escrow, projectId);
        let activeAllocation = milestoneActiveAllocation(milestones, projectId);
        let available = if (escrowBalance < activeAllocation) { 0 } else { escrowBalance - activeAllocation };
        let pendingAllocation = activeAllocation;
        let counts = milestoneCounts(milestones, projectId);
        let fundingStatus : Types.ProjectFundingStatus =
          if (totalVerified == 0) { #unfunded } else if (counts.2 == counts.0 and counts.0 > 0) {
            #completed
          } else if (activeAllocation >= escrowBalance and escrowBalance > 0) {
            #fullyAllocated
          } else { #partiallyFunded };
        ?{
          projectId;
          fundingGoal = project.fundingGoal;
          totalVerifiedDeposits = totalVerified;
          totalEscrowBalance = escrowBalance;
          totalMilestoneAllocation = totalAllocation;
          totalReleased;
          remainingAvailableEscrow = available;
          pendingMilestoneAllocations = pendingAllocation;
          fundingStatus;
          milestoneCount = counts.0;
          completedMilestoneCount = counts.1;
          releasedMilestoneCount = counts.2;
        };
      };
    };
  };

  public func milestonePaymentStatus(
    milestones : Types.MilestoneState,
    milestoneId : Nat,
  ) : ?Types.MilestonePaymentStatus {
    switch (milestones.milestones.get(milestoneId)) {
      case null { null };
      case (?milestone) {
        switch (milestones.releases.get(milestoneId)) {
          case null {
            ?{
              milestoneId;
              projectId = milestone.projectId;
              status = milestone.status;
              amount = milestone.amount;
              allocatedAmount = milestone.amount;
              evidenceSubmitted = milestone.evidence != null;
              evidenceApproved = switch (milestone.evidenceDecision) {
                case (?decision) { decision.outcome == #approved };
                case null { false };
              };
              releaseStatus = #notReleased;
              releaseTransactionId = null;
              blockIndex = null;
              fee = null;
              settledAt = null;
            };
          };
          case (?release) {
            ?{
              milestoneId;
              projectId = milestone.projectId;
              status = milestone.status;
              amount = milestone.amount;
              allocatedAmount = milestone.amount;
              evidenceSubmitted = milestone.evidence != null;
              evidenceApproved = switch (milestone.evidenceDecision) {
                case (?decision) { decision.outcome == #approved };
                case null { false };
              };
              releaseStatus = switch (release.status) {
                case (#released(blockIndex)) { #released(blockIndex) };
                case (_) { #notReleased };
              };
              releaseTransactionId = switch (release.status) {
                case (#released(_)) { ?{
                  transactionType = #release;
                  sourceId = milestoneId;
                } };
                case (_) { null };
              };
              blockIndex = release.blockIndex;
              fee = release.fee;
              settledAt = release.settledAt;
            };
          };
        };
      };
    };
  };

  public func overallStatistics(
    registry : Types.RegistryState,
    escrow : Types.EscrowState,
    milestones : Types.MilestoneState,
  ) : Types.OverallFundingStatistics {
    var projectCount = 0;
    var totalFundingGoal = 0;
    var totalVerifiedDeposits = 0;
    var totalEscrowBalance = 0;
    var totalAllocation = 0;
    var totalReleased = 0;
    var remaining = 0;
    var pendingAllocation = 0;
    var releasedMilestoneCount = 0;
    var milestonePaymentCount = 0;
    let projectSummaries = List.empty<Types.ProjectFundingSummary>();
    for (project in registry.projects.values()) {
      projectCount += 1;
      totalFundingGoal += project.fundingGoal;
      totalVerifiedDeposits += totalVerifiedDepositsFor(escrow, project.id);
      totalAllocation += totalMilestoneAllocation(milestones, project.id);
      totalReleased += totalReleasedAmount(milestones, project.id);
      let projectEscrow = Escrow.deposited(escrow, project.id);
      totalEscrowBalance += projectEscrow;
      let activeAllocation = milestoneActiveAllocation(milestones, project.id);
      pendingAllocation += activeAllocation;
      remaining += if (projectEscrow < activeAllocation) { 0 } else { projectEscrow - activeAllocation };
      switch (fundingSummary(registry, escrow, milestones, project.id)) {
        case (?summary) { projectSummaries.add(summary) };
        case null {};
      };
      let counts = milestoneCounts(milestones, project.id);
      releasedMilestoneCount += counts.2;
      milestonePaymentCount += counts.0;
    };
    {
      projectCount;
      totalFundingGoal;
      totalVerifiedDeposits;
      totalEscrowBalance;
      totalMilestoneAllocation = totalAllocation;
      totalReleased;
      remainingAvailableEscrow = remaining;
      pendingMilestoneAllocations = pendingAllocation;
      projectSummaries = projectSummaries.toArray();
      milestonePaymentCount;
      releasedMilestoneCount;
    };
  };

  public func auditPage(
    registry : Types.RegistryState,
    escrow : Types.EscrowState,
    milestones : Types.MilestoneState,
    projectId : ?Nat,
    cursor : ?Nat,
    limit : Nat,
  ) : Types.AuditPageResult {
    if (limit == 0 or limit > maxPage) { return #err(#invalidPage) };
    let offset = switch (cursor) { case null { 0 }; case (?value) { value } };
    let records = List.empty<Types.AuditRecord>();
    var nextId = 1;

    var depositId = 1;
    while (depositId < escrow.nextDepositId) {
      switch (escrow.deposits.get(depositId)) {
        case (?deposit) {
          if (projectId == null or projectId == ?deposit.projectId) {
            switch (deposit.status) {
              case (#credited(blockIndex)) {
                let timestamp = switch (deposit.reconciledAt) {
                  case (?value) { value };
                  case null { Nat64ToInt(deposit.createdAtTime) };
                };
                records.add({
                  id = nextId;
                  eventType = #deposit;
                  projectId = deposit.projectId;
                  milestoneId = null;
                  principal = deposit.payer;
                  timestamp;
                  transactionReference = ?{
                    transactionType = #deposit;
                    sourceId = deposit.id;
                  };
                  details = "Corporate deposit confirmed on ledger.";
                });
                nextId += 1;
                records.add({
                  id = nextId;
                  eventType = #projectFundingChange;
                  projectId = deposit.projectId;
                  milestoneId = null;
                  principal = deposit.payer;
                  timestamp;
                  transactionReference = ?{
                    transactionType = #deposit;
                    sourceId = deposit.id;
                  };
                  details = "Verified project escrow balance increased.";
                });
                nextId += 1;
              };
              case (_) {};
            };
          };
        };
        case null {};
      };
      depositId += 1;
    };

    for (milestone in milestones.milestones.values()) {
      if (projectId == null or projectId == ?milestone.projectId) {
        let owner = switch (registry.proposals.get(milestone.proposalId)) {
          case (?proposal) { proposal.owner };
          case null { Principal.fromText("2vxsx-fae") };
        };
        records.add({
          id = nextId;
          eventType = #milestoneCreation;
          projectId = milestone.projectId;
          milestoneId = ?milestone.id;
          principal = owner;
          timestamp = milestone.createdAt;
          transactionReference = null;
          details = "Milestone allocation was created.";
        });
        nextId += 1;
        if (milestone.status != #deleted) {
          records.add({
            id = nextId;
            eventType = #milestoneAllocation;
            projectId = milestone.projectId;
            milestoneId = ?milestone.id;
            principal = owner;
            timestamp = milestone.createdAt;
            transactionReference = null;
            details = "Milestone amount was allocated from project escrow.";
          });
          nextId += 1;
        };
        switch (milestone.evidence) {
          case (?evidence) {
            records.add({
              id = nextId;
              eventType = #evidenceSubmission;
              projectId = milestone.projectId;
              milestoneId = ?milestone.id;
              principal = evidence.submittedBy;
              timestamp = evidence.submittedAt;
              transactionReference = null;
              details = "Milestone evidence was submitted.";
            });
            nextId += 1;
          };
          case null {};
        };
        switch (milestone.evidenceDecision) {
          case (?decision) {
            records.add({
              id = nextId;
              eventType = #milestoneApproval;
              projectId = milestone.projectId;
              milestoneId = ?milestone.id;
              principal = decision.by;
              timestamp = decision.at;
              transactionReference = null;
              details = if (decision.outcome == #approved) {
                "Milestone evidence was approved."
              } else { "Milestone evidence was rejected." };
            });
            nextId += 1;
          };
          case null {};
        };
        switch (milestones.releases.get(milestone.id)) {
          case (?release) {
            switch (release.status) {
              case (#released(blockIndex)) {
                let timestamp = switch (release.settledAt) {
                  case (?value) { value };
                  case null { Nat64ToInt(release.createdAtTime) };
                };
                let reference = ?{
                  transactionType = #release;
                  sourceId = milestone.id;
                };
                records.add({
                  id = nextId;
                  eventType = #fundRelease;
                  projectId = milestone.projectId;
                  milestoneId = ?milestone.id;
                  principal = release.initiatedBy;
                  timestamp;
                  transactionReference = reference;
                  details = "Milestone funds were released on confirmation.";
                });
                nextId += 1;
                records.add({
                  id = nextId;
                  eventType = #projectFundingChange;
                  projectId = milestone.projectId;
                  milestoneId = ?milestone.id;
                  principal = release.initiatedBy;
                  timestamp;
                  transactionReference = reference;
                  details = "Verified project escrow balance decreased after release.";
                });
              };
              case (_) {};
            };
          };
          case null {};
        };
      };
    };

    let sorted = sortAuditNewest(records.toArray());
    if (offset > sorted.size()) { return #err(#invalidPage) };
    let endExclusive = offset + limit;
    let safeEnd = if (endExclusive > sorted.size()) { sorted.size() } else { endExclusive };
    let pageItems = List.empty<Types.AuditRecord>();
    var index = offset;
    while (index < safeEnd) {
      pageItems.add(sorted[index]);
      index += 1;
    };
    let next = if (safeEnd < sorted.size()) { ?safeEnd } else { null };
    #ok({ items = pageItems.toArray(); next });
  };

  func sortAuditNewest(items : [Types.AuditRecord]) : [Types.AuditRecord] {
    let ordered = List.empty<Types.AuditRecord>();
    var remaining = items.size();
    while (remaining > 0) {
      var bestIndex : ?Nat = null;
      var index = 0;
      while (index < items.size()) {
        if (not auditSelected(ordered, items[index])) {
          switch (bestIndex) {
            case null { bestIndex := ?index };
            case (?current) {
              let candidate = items[index];
              let best = items[current];
              if (candidate.timestamp > best.timestamp or
                (candidate.timestamp == best.timestamp and candidate.id > best.id)) {
                bestIndex := ?index;
              };
            };
          };
        };
        index += 1;
      };
      switch (bestIndex) {
        case (?chosen) { ordered.add(items[chosen]) };
        case null {};
      };
      remaining -= 1;
    };
    ordered.toArray();
  };

  func auditSelected(ordered : List.List<Types.AuditRecord>, candidate : Types.AuditRecord) : Bool {
    for (record in ordered.values()) {
      if (record.id == candidate.id and record.timestamp == candidate.timestamp) { return true };
    };
    false;
  };

  func matchesType(filter : ?Types.TransactionType, value : Types.TransactionType) : Bool {
    switch (filter) { case null { true }; case (?expected) { expected == value } };
  };

  func matchesStatus(filter : ?Types.TransactionStatus, value : Types.TransactionStatus) : Bool {
    switch (filter) { case null { true }; case (?expected) { expected == value } };
  };

  func blockSeen(entries : List.List<(Nat, Types.TransactionType)>, blockIndex : Nat) : Bool {
    for ((existing, _) in entries.values()) {
      if (existing == blockIndex) { return true };
    };
    false;
  };

  func sortNewest(items : [Types.ProjectTransaction]) : [Types.ProjectTransaction] {
    let ordered = List.empty<Types.ProjectTransaction>();
    let selected = List.empty<Nat>();
    var remaining = items.size();
    while (remaining > 0) {
      var bestIndex : ?Nat = null;
      var index = 0;
      while (index < items.size()) {
        if (not selectedIndex(selected, index)) {
          switch (bestIndex) {
            case null { bestIndex := ?index };
            case (?current) {
              let candidate = items[index];
              let best = items[current];
              if (
                candidate.timestamp > best.timestamp
                or (candidate.timestamp == best.timestamp and transactionTie(candidate.id, best.id))
              ) { bestIndex := ?index };
            };
          };
        };
        index += 1;
      };
      switch (bestIndex) {
        case (?chosen) {
          ordered.add(items[chosen]);
          selected.add(chosen);
        };
        case null {};
      };
      remaining -= 1;
    };
    ordered.toArray();
  };

  func selectedIndex(selected : List.List<Nat>, index : Nat) : Bool {
    for (value in selected.values()) {
      if (value == index) { return true };
    };
    false;
  };

  func transactionTie(left : Types.TransactionId, right : Types.TransactionId) : Bool {
    if (left.sourceId != right.sourceId) { left.sourceId > right.sourceId } else {
      switch (left.transactionType, right.transactionType) {
        case (#release, #deposit) { true };
        case (_, _) { false };
      };
    };
  };

  func Nat64ToInt(value : Nat64) : Int {
    value.toNat();
  };

  func totalVerifiedDeposits(escrow : Types.EscrowState, projectId : Nat) : Nat {
    totalVerifiedDepositsFor(escrow, projectId);
  };

  func totalVerifiedDepositsFor(escrow : Types.EscrowState, projectId : Nat) : Nat {
    var total = 0;
    var id = 1;
    while (id < escrow.nextDepositId) {
      switch (escrow.deposits.get(id)) {
        case (?deposit) {
          if (deposit.projectId == projectId) {
            switch (deposit.status) {
              case (#credited(_)) { total += deposit.amount };
              case (_) {};
            };
          };
        };
        case null {};
      };
      id += 1;
    };
    total;
  };

  func milestoneActiveAllocation(milestones : Types.MilestoneState, projectId : Nat) : Nat {
    var total = 0;
    for (milestone in milestones.milestones.values()) {
      if (milestone.projectId == projectId and milestone.status != #deleted and milestone.status != #released) {
        total += milestone.amount;
      };
    };
    total;
  };

  func totalMilestoneAllocation(milestones : Types.MilestoneState, projectId : Nat) : Nat {
    var total = 0;
    for (milestone in milestones.milestones.values()) {
      if (milestone.projectId == projectId and milestone.status != #deleted) {
        total += milestone.amount;
      };
    };
    total;
  };

  func totalReleasedAmount(milestones : Types.MilestoneState, projectId : Nat) : Nat {
    var total = 0;
    for (release in milestones.releases.values()) {
      if (release.projectId == projectId) {
        switch (release.status) {
          case (#released(_)) { total += release.amount };
          case (_) {};
        };
      };
    };
    total;
  };

  func milestoneCounts(milestones : Types.MilestoneState, projectId : Nat) : (Nat, Nat, Nat) {
    var milestoneCount = 0;
    var completedCount = 0;
    var releasedCount = 0;
    for (milestone in milestones.milestones.values()) {
      if (milestone.projectId == projectId and milestone.status != #deleted) {
        milestoneCount += 1;
        switch (milestone.evidenceDecision) {
          case (?decision) { if (decision.outcome == #approved) { completedCount += 1 } };
          case null {};
        };
        if (milestone.status == #released) { releasedCount += 1 };
      };
    };
    (milestoneCount, completedCount, releasedCount);
  };
};
