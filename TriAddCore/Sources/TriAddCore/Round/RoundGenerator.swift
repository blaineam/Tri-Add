import Foundation

/// Builds puzzles. The key guarantee: the target is *constructed* from two real
/// bubbles (`combine(a, b, mode)`), so a solution always exists in whichever
/// mode is active. A third distractor bubble is then validated so that
///   1. it is perceptually distinct from both components (>= ΔE floor), and
///   2. neither alternate pair (a,c)/(b,c) also solves,
/// giving exactly one solving pair. Everything is driven through `SeededRNG`, so
/// the same seed yields byte-identical rounds on every device.
public struct RoundGenerator: Sendable {

    public let curve: DifficultyCurve

    public init(curve: DifficultyCurve = DifficultyCurve()) {
        self.curve = curve
    }

    public func makeRound(index: Int, d: Double, mode: MixMode,
                          isInversionRound: Bool, rng: inout SeededRNG) -> Round {
        makeRound(index: index, d: d, mode: mode, isInversionRound: isInversionRound,
                  minDEOverride: nil, rng: &rng)
    }

    /// Test seam: `minDEOverride` replaces the curve's ΔE floor so tests can
    /// force the relaxation loop and the hand-built fallback board.
    func makeRound(index: Int, d: Double, mode: MixMode,
                   isInversionRound: Bool, minDEOverride: Double?,
                   rng: inout SeededRNG) -> Round {
        let step = curve.channelStep(d)
        let gap = curve.distractorMaxChannelGap(d)
        let minDE = minDEOverride ?? curve.minPerceptualDelta(d)
        let idEps = step * 0.5 + 1e-9
        let levels = max(2, Int((1.0 / step).rounded()) + 1)

        // Rejection sampling with progressive relaxation: if the constraints are
        // too tight to satisfy (rare at extreme d), ease the ΔE floor and widen
        // the gap so generation always terminates with a valid one-solution
        // board rather than spinning.
        var attemptDE = minDE
        var attemptGap = gap
        for _ in 0..<6 {
            if let round = attempt(index: index, d: d, mode: mode,
                                   isInversionRound: isInversionRound, step: step,
                                   minDE: attemptDE, gap: attemptGap,
                                   idEps: idEps, levels: levels, rng: &rng) {
                return round
            }
            attemptDE *= 0.7
            attemptGap = min(0.9, attemptGap * 1.4)
        }

        // Absolute fallback: a hand-built primary additive-style board that is
        // always valid (red + green = yellow), quantized to this round's step.
        return fallbackRound(index: index, d: d, mode: mode,
                             isInversionRound: isInversionRound, step: step, rng: &rng)
    }

    /// Random quantized color that is not the mode's identity (an identity
    /// bubble would contribute nothing to a mix → degenerate round).
    func randomColor(mode: MixMode, levels: Int, step: Double, idEps: Double,
                             rng: inout SeededRNG) -> ColorValue {
        for _ in 0..<24 {
            let c = ColorValue(
                r: min(1, Double(rng.nextInt(levels)) * step),
                g: min(1, Double(rng.nextInt(levels)) * step),
                b: min(1, Double(rng.nextInt(levels)) * step)
            )
            let isIdentity = mode == .additive
                ? c.isNearBlack(epsilon: idEps)
                : c.isNearWhite(epsilon: idEps)
            if !isIdentity { return c }
        }
        return mode == .additive
            ? ColorValue(r: min(1, step * Double(levels - 1)), g: 0, b: 0)
            : ColorValue(r: 0, g: min(1, step * Double(levels - 1)), b: min(1, step * Double(levels - 1)))
    }

    func attempt(index: Int, d: Double, mode: MixMode,
                         isInversionRound: Bool, step: Double, minDE: Double,
                         gap: Double, idEps: Double, levels: Int,
                         rng: inout SeededRNG) -> Round? {
        for _ in 0..<160 {
            let a = randomColor(mode: mode, levels: levels, step: step, idEps: idEps, rng: &rng)
            let b = randomColor(mode: mode, levels: levels, step: step, idEps: idEps, rng: &rng)
            if ColorMath.deltaE(a, b) < minDE { continue }

            let target = MixEngine.combine(a, b, mode: mode).quantized(step: step)
            // Reject targets that collapse to an unreadable extreme.
            if target.isNearBlack(epsilon: idEps) || target.isNearWhite(epsilon: idEps) {
                continue
            }
            // The (a,b) pair must genuinely reproduce the (quantized) target.
            guard MixEngine.isCorrect(a, b, target: target, mode: mode, step: step) else {
                continue
            }

            // Find a distractor c with exactly-one-solution + distinctness.
            for _ in 0..<120 {
                let c = randomColor(mode: mode, levels: levels, step: step, idEps: idEps, rng: &rng)
                if ColorMath.deltaE(c, a) < minDE { continue }
                if ColorMath.deltaE(c, b) < minDE { continue }
                // No second solution.
                if MixEngine.isCorrect(a, c, target: target, mode: mode, step: step) { continue }
                if MixEngine.isCorrect(b, c, target: target, mode: mode, step: step) { continue }
                // Prefer a tempting distractor: its mix with one component should
                // land near the target in raw channel space (a believable
                // near-miss) yet stay perceptually distinct.
                let mixAC = MixEngine.combine(a, c, mode: mode)
                let mixBC = MixEngine.combine(b, c, mode: mode)
                let temptingAC = ColorMath.maxChannelDistance(mixAC, target) <= gap
                    && ColorMath.deltaE(mixAC, target) >= minDE * 0.5
                let temptingBC = ColorMath.maxChannelDistance(mixBC, target) <= gap
                    && ColorMath.deltaE(mixBC, target) >= minDE * 0.5
                if !(temptingAC || temptingBC) { continue }

                return assemble(index: index, d: d, mode: mode,
                                isInversionRound: isInversionRound, step: step,
                                target: target, components: (a, b), distractor: c, rng: &rng)
            }
        }
        return nil
    }

    func assemble(index: Int, d: Double, mode: MixMode,
                          isInversionRound: Bool, step: Double, target: ColorValue,
                          components: (ColorValue, ColorValue), distractor: ColorValue,
                          rng: inout SeededRNG) -> Round {
        // Deterministic shuffle of the three colors into board slots.
        var slots = [components.0, components.1, distractor]
        for i in stride(from: slots.count - 1, to: 0, by: -1) {
            let j = rng.nextInt(i + 1)
            slots.swapAt(i, j)
        }
        let aIdx = slots.firstIndex(of: components.0)!
        var bIdx = slots.firstIndex(of: components.1)!
        if bIdx == aIdx {
            // Components happened to be equal colors after quantization — find
            // the other matching slot.
            bIdx = slots.indices.first { $0 != aIdx && slots[$0] == components.1 } ?? bIdx
        }
        let bubbles = slots.map { ComponentColor(id: rng.nextUUID(), color: $0) }
        return Round(id: rng.nextUUID(), index: index, mode: mode, target: target,
                     bubbles: bubbles, step: step, d: d,
                     isInversionRound: isInversionRound,
                     previewBudget: curve.previewBudget(d),
                     solutionPair: BubblePair(aIdx, bIdx))
    }

    func fallbackRound(index: Int, d: Double, mode: MixMode,
                               isInversionRound: Bool, step: Double,
                               rng: inout SeededRNG) -> Round {
        let a: ColorValue, b: ColorValue, c: ColorValue
        if mode == .additive {
            a = ColorValue(r: 1, g: 0, b: 0)   // red
            b = ColorValue(r: 0, g: 1, b: 0)   // green  → red+green = yellow
            c = ColorValue(r: 0, g: 0, b: 1)   // blue (distractor)
        } else {
            a = ColorValue(r: 0, g: 1, b: 1)   // cyan
            b = ColorValue(r: 1, g: 1, b: 0)   // yellow → cyan*yellow = green
            c = ColorValue(r: 1, g: 0, b: 1)   // magenta (distractor)
        }
        let target = MixEngine.combine(a, b, mode: mode).quantized(step: step)
        return assemble(index: index, d: d, mode: mode,
                        isInversionRound: isInversionRound, step: step,
                        target: target, components: (a, b), distractor: c, rng: &rng)
    }
}
