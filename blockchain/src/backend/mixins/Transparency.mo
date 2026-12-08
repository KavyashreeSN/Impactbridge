import Types "../types";
import TransparencyLib "../lib/Transparency";

mixin (
  registry : Types.RegistryState,
  escrow : Types.EscrowState,
  milestones : Types.MilestoneState,
) {
  public query func getProjectTransactionHistory(
    projectId : Nat,
    cursor : ?Nat,
    limit : Nat,
    transactionType : ?Types.TransactionType,
    transactionStatus : ?Types.TransactionStatus,
  ) : async Types.TransactionPageResult {
    TransparencyLib.transactionPage(
      escrow,
      milestones,
      projectId,
      cursor,
      limit,
      transactionType,
      transactionStatus,
    );
  };

  public query func getTransactionDetails(
    projectId : Nat,
    transactionId : Types.TransactionId,
  ) : async Types.ProjectTransactionResult {
    TransparencyLib.transactionDetails(
      escrow,
      milestones,
      projectId,
      transactionId,
    );
  };

  public query func getProjectFundingSummary(projectId : Nat) : async ?Types.ProjectFundingSummary {
    TransparencyLib.fundingSummary(registry, escrow, milestones, projectId);
  };

  public query func getMilestonePaymentStatus(milestoneId : Nat) : async ?Types.MilestonePaymentStatus {
    TransparencyLib.milestonePaymentStatus(milestones, milestoneId);
  };

  public query func getOverallFundingStatistics() : async Types.OverallFundingStatistics {
    TransparencyLib.overallStatistics(registry, escrow, milestones);
  };

  public query func getAuditRecords(
    projectId : ?Nat,
    cursor : ?Nat,
    limit : Nat,
  ) : async Types.AuditPageResult {
    TransparencyLib.auditPage(registry, escrow, milestones, projectId, cursor, limit);
  };
};
