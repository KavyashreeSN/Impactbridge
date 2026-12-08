import Array "mo:core/Array";
import Nat "mo:core/Nat";
import Nat8 "mo:core/Nat8";
import Nat64 "mo:core/Nat64";

// 32-byte project subaccount. The last eight bytes are the project id.
module {
  public let maxProjectId : Nat = 18_446_744_073_709_551_615;

  public func derive(projectId : Nat) : { #ok : Blob; #err } {
    if (projectId > maxProjectId) { #err } else {
      let (b0, b1, b2, b3, b4, b5, b6, b7) = Nat64.explode(projectId.toNat64());
      let bytes : [Nat8] = [
        0x43, 0x53, 0x52, 0x01,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        b0, b1, b2, b3, b4, b5, b6, b7,
      ];
      if (bytes.size() != 32) { #err } else { #ok(bytes.toBlob()) };
    };
  };

  public func zero() : Blob {
    Array.repeat<Nat8>(0, 32).toBlob();
  };
};
