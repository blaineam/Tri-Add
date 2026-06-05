import Foundation

/// Color distance + matching helpers.
///
/// Two distances are used for two different jobs:
///   * `maxChannelDistance` — cheap, mode-agnostic; how the generator places
///     distractors a controlled "gap" away from the answer.
///   * `deltaE` (CIE76) — perceptual; the hard floor that guarantees every
///     option stays visually distinct even when the raw channel gap shrinks
///     at high difficulty. This is what keeps colors "distinct enough to fit
///     the level of difficulty" rather than collapsing into guesswork.
public enum ColorMath {

    /// Maximum per-channel absolute difference.
    public static func maxChannelDistance(_ a: ColorValue, _ b: ColorValue) -> Double {
        max(abs(a.r - b.r), max(abs(a.g - b.g), abs(a.b - b.b)))
    }

    /// Euclidean distance in normalized RGB (helper for generation heuristics).
    public static func rgbDistance(_ a: ColorValue, _ b: ColorValue) -> Double {
        let dr = a.r - b.r, dg = a.g - b.g, db = a.b - b.b
        return (dr * dr + dg * dg + db * db).squareRoot()
    }

    /// Perceptual distance, CIE76 ΔE in CIELAB. Reference scale: ~1 is the
    /// just-noticeable difference; ~2.3 is noticeable to a careful eye. The
    /// generator keeps every distractor at `>= minPerceptualDelta(d)`.
    public static func deltaE(_ a: ColorValue, _ b: ColorValue) -> Double {
        let la = toLab(a), lb = toLab(b)
        let dL = la.L - lb.L, dA = la.a - lb.a, dB = la.b - lb.b
        return (dL * dL + dA * dA + dB * dB).squareRoot()
    }

    /// sRGB → CIELAB (D65). Input channels are treated as gamma-encoded sRGB.
    public static func toLab(_ c: ColorValue) -> (L: Double, a: Double, b: Double) {
        func lin(_ v: Double) -> Double {
            v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        let r = lin(c.r), g = lin(c.g), b = lin(c.b)
        // sRGB → XYZ (D65)
        let x = r * 0.4124 + g * 0.3576 + b * 0.1805
        let y = r * 0.2126 + g * 0.7152 + b * 0.0722
        let z = r * 0.0193 + g * 0.1192 + b * 0.9505
        // Reference white D65
        let xn = 0.95047, yn = 1.0, zn = 1.08883
        func f(_ t: Double) -> Double {
            t > 0.008856 ? pow(t, 1.0 / 3.0) : (7.787 * t) + (16.0 / 116.0)
        }
        let fx = f(x / xn), fy = f(y / yn), fz = f(z / zn)
        let L = (116 * fy) - 16
        let aa = 500 * (fx - fy)
        let bb = 200 * (fy - fz)
        return (L, aa, bb)
    }

    /// Two colors are "equal" at a given quantization step if every channel is
    /// within half a step (plus a tiny epsilon for float noise).
    public static func matches(_ a: ColorValue, _ b: ColorValue, step: Double) -> Bool {
        let eps = step / 2 + 1e-9
        return abs(a.r - b.r) <= eps
            && abs(a.g - b.g) <= eps
            && abs(a.b - b.b) <= eps
    }
}
