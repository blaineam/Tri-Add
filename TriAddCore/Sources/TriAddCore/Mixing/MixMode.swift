import Foundation

/// The two ways colors combine in Tri-Add.
///
///   * `.additive`    — light mixing. Start from black; channels add toward
///                      white (red light + green light = yellow light). This
///                      is the original 2014 game's mechanic.
///   * `.subtractive` — pigment mixing. Start from white; channels multiply
///                      toward black (cyan paint × yellow paint = green). The
///                      physically-grounded dual of additive: white is the
///                      identity (adds no pigment), black absorbs everything.
///
/// An *inversion stage* flips whichever mode is active to the other.
public enum MixMode: String, Codable, Sendable, CaseIterable {
    case additive
    case subtractive

    /// The neutral starting color you build away from.
    public var startColor: ColorValue {
        self == .additive ? .black : .white
    }

    /// The flipped mode (used by inversion stages).
    public var inverted: MixMode {
        self == .additive ? .subtractive : .additive
    }

    /// Short label for the persistent on-screen mode indicator.
    public var shortLabel: String {
        self == .additive
            ? String(localized: "LIGHT", bundle: .module)
            : String(localized: "PAINT", bundle: .module)
    }

    public var displayName: String {
        self == .additive
            ? String(localized: "Additive (Light)", bundle: .module)
            : String(localized: "Subtractive (Paint)", bundle: .module)
    }
}
