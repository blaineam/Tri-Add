import Foundation

/// The one small seam between "what a player owns" and "what the app unlocks".
///
/// Every game in the portfolio gates its optional extras through a type that
/// answers `isUnlocked`. Besides the player's own one-time packs, the Player
/// Won subscription bundle plugs in here as another ``PackEntitlementSource``
/// (any active source unlocks every pack), with no change to the gating code
/// or the UI.
protocol PackEntitlementSource: Sendable {
    /// Cheap, offline-safe answer; may be a cached value.
    var isActive: Bool { get }
}

/// A source that is never active.
struct NoBundleEntitlement: PackEntitlementSource {
    var isActive: Bool { false }
}
