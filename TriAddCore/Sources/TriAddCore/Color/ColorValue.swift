import Foundation

/// A color in normalized RGB space, each channel in `0...1`.
///
/// The engine works in continuous floats. Quantization (the difficulty knob
/// that controls how many distinct channel levels exist) is applied
/// explicitly via `quantized(step:)` — it is never baked into stored values.
/// This is deliberately framework-free (no UIColor / CGColor) so it links
/// into the watchOS target and the pure test bundle.
public struct ColorValue: Codable, Sendable, Equatable, Hashable {
    public var r: Double
    public var g: Double
    public var b: Double

    public init(r: Double, g: Double, b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }

    public static let black = ColorValue(r: 0, g: 0, b: 0)
    public static let white = ColorValue(r: 1, g: 1, b: 1)

    /// Clamp every channel into `0...1`.
    public func clamped() -> ColorValue {
        ColorValue(r: min(1, max(0, r)),
                   g: min(1, max(0, g)),
                   b: min(1, max(0, b)))
    }

    /// Round each channel to the nearest multiple of `step` (the active
    /// difficulty quantization). `step <= 0` returns the value unchanged.
    public func quantized(step: Double) -> ColorValue {
        guard step > 0 else { return self }
        func q(_ v: Double) -> Double {
            let levels = (v / step).rounded()
            return min(1, max(0, levels * step))
        }
        return ColorValue(r: q(r), g: q(g), b: q(b))
    }

    /// Per-channel complement `(1-r, 1-g, 1-b)` — used by subtractive math.
    public var complement: ColorValue {
        ColorValue(r: 1 - r, g: 1 - g, b: 1 - b)
    }

    /// True if every channel is within `epsilon` of black (the additive start).
    public func isNearBlack(epsilon: Double) -> Bool {
        r <= epsilon && g <= epsilon && b <= epsilon
    }

    /// True if every channel is within `epsilon` of white (the subtractive start).
    public func isNearWhite(epsilon: Double) -> Bool {
        r >= 1 - epsilon && g >= 1 - epsilon && b >= 1 - epsilon
    }
}
