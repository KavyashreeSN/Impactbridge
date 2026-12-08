import Types "../types";

// Pure descriptions of this canister. No actor state lives here.
module {
  public let serviceName = "ImpactBridge CSR";
  public let phase : Nat = 6;
  public let description = "Phase 6 canister. Public project transaction history and funding summaries are derived from confirmed ICRC-2 deposits and confirmed ICRC-1 milestone releases. Unverified deposits and pending or failed releases are excluded.";

  public func health() : Types.Health {
    {
      status = "ok";
      phase = phase;
      service = serviceName;
    };
  };

  public func metadata() : Types.Metadata {
    {
      service = serviceName;
      phase = phase;
      description = description;
    };
  };
};
