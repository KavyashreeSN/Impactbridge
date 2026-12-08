import Principal "mo:core/Principal";
import Types "types";
import FoundationMixin "mixins/Foundation";
import AuthMixin "mixins/Auth";
import ProjectsMixin "mixins/Projects";
import EscrowMixin "mixins/Escrow";
import MilestonesMixin "mixins/Milestones";
import TransparencyMixin "mixins/Transparency";

// Composition root. Public methods stay in mixins.
// Stable fields have no initializers; migrations supply them.
actor Backend {
  let foundation : Types.FoundationState;
  let directory : Types.DirectoryState;
  let registry : Types.RegistryState;
  let escrow : Types.EscrowState;
  let milestones : Types.MilestoneState;

  func canister() : Principal {
    Principal.fromActor(Backend);
  };

  include FoundationMixin(foundation);
  include AuthMixin(directory);
  include ProjectsMixin(directory, registry);
  include EscrowMixin(directory, registry, escrow, canister);
  include MilestonesMixin(directory, registry, escrow, milestones, canister);
  include TransparencyMixin(registry, escrow, milestones);
};
