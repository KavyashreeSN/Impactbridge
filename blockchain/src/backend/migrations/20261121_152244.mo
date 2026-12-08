// Fresh-install initialization for the Phase 1 canister.
// OldActor is empty because this project has no earlier stable state.
module {
  type OldActor = {};
  type NewActor = {
    foundation : { var pingCount : Nat };
  };

  public func migration(_old : OldActor) : NewActor {
    {
      foundation = { var pingCount = 0 };
    };
  };
};
