import Foundation

/// The pure color-combination math. Both models are **commutative** and
/// **associative** so the order the player drags two bubbles together never
/// changes the result, and both stay inside the `0...1` gamut.
public enum MixEngine {

    /// Combine two colors under the given mode.
    public static func combine(_ a: ColorValue, _ b: ColorValue, mode: MixMode) -> ColorValue {
        switch mode {
        case .additive:
            // Light mixing: sum channels toward white, clamp at 1.
            return ColorValue(r: a.r + b.r, g: a.g + b.g, b: a.b + b.b).clamped()
        case .subtractive:
            // Pigment mixing: multiply channels toward black. White (1,1,1)
            // is the identity; any zero channel stays zero.
            return ColorValue(r: a.r * b.r, g: a.g * b.g, b: a.b * b.b)
        }
    }

    /// True if mixing `a` and `b` under `mode` reproduces `target`, compared at
    /// the round's quantization `step`. Both the mix and the target are
    /// quantized before comparison so floating-point dust never fails a match.
    public static func isCorrect(_ a: ColorValue, _ b: ColorValue,
                                 target: ColorValue, mode: MixMode, step: Double) -> Bool {
        let mixed = combine(a, b, mode: mode).quantized(step: step)
        return ColorMath.matches(mixed, target.quantized(step: step), step: step)
    }

    /// True if the *unquantized* mix matches the target within a tiny epsilon —
    /// a "perfect" solve, which earns bonus score and can grant a life.
    public static func isExact(_ a: ColorValue, _ b: ColorValue,
                               target: ColorValue, mode: MixMode) -> Bool {
        ColorMath.matches(combine(a, b, mode: mode), target, step: 2e-4)
    }
}
