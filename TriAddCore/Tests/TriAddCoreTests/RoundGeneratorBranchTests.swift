import XCTest
@testable import TriAddCore

/// Covers the rarely-taken RoundGenerator branches: ΔE relaxation, the
/// hand-built fallback board, identity-colour fallback, and the equal-component
/// slot resolution in `assemble`.
final class RoundGeneratorBranchTests: XCTestCase {

    private let gen = RoundGenerator()

    func testImpossibleDeltaEFloorFallsBackToValidAdditiveBoard() {
        var rng = SeededRNG(seed: 5)
        let r = gen.makeRound(index: 3, d: 0.4, mode: .additive, isInversionRound: true,
                              minDEOverride: 10_000, rng: &rng)
        assertValidSingleSolution(r, mode: .additive)
        XCTAssertEqual(r.index, 3)
        XCTAssertTrue(r.isInversionRound)
        let colors = Set(r.bubbles.map(\.color))
        XCTAssertEqual(colors, [ColorValue(r: 1, g: 0, b: 0), ColorValue(r: 0, g: 1, b: 0), ColorValue(r: 0, g: 0, b: 1)])
    }

    func testImpossibleDeltaEFloorFallsBackToValidSubtractiveBoard() {
        var rng = SeededRNG(seed: 6)
        let r = gen.makeRound(index: 0, d: 0.9, mode: .subtractive, isInversionRound: false,
                              minDEOverride: 10_000, rng: &rng)
        assertValidSingleSolution(r, mode: .subtractive)
        let colors = Set(r.bubbles.map(\.color))
        XCTAssertEqual(colors, [ColorValue(r: 0, g: 1, b: 1), ColorValue(r: 1, g: 1, b: 0), ColorValue(r: 1, g: 0, b: 1)])
    }

    func testFallbackIsDeterministicPerSeed() {
        var a = SeededRNG(seed: 99), b = SeededRNG(seed: 99)
        let r1 = gen.makeRound(index: 1, d: 0.2, mode: .additive, isInversionRound: false, minDEOverride: 1e6, rng: &a)
        let r2 = gen.makeRound(index: 1, d: 0.2, mode: .additive, isInversionRound: false, minDEOverride: 1e6, rng: &b)
        XCTAssertEqual(r1, r2)
    }

    func testAttemptReturnsNilWhenConstraintsUnsatisfiable() {
        var rng = SeededRNG(seed: 1)
        let step = gen.curve.channelStep(0.5)
        let r = gen.attempt(index: 0, d: 0.5, mode: .additive, isInversionRound: false,
                            step: step, minDE: 10_000, gap: 0.3, idEps: step * 0.5,
                            levels: Int((1 / step).rounded()) + 1, rng: &rng)
        XCTAssertNil(r)
    }

    func testRandomColorFallsBackWhenEveryDrawIsIdentity() {
        var rng = SeededRNG(seed: 2)
        // idEps larger than any channel sum makes every sample an "identity".
        let add = gen.randomColor(mode: .additive, levels: 5, step: 0.25, idEps: 10, rng: &rng)
        XCTAssertEqual(add, ColorValue(r: 1, g: 0, b: 0))
        let sub = gen.randomColor(mode: .subtractive, levels: 5, step: 0.25, idEps: 10, rng: &rng)
        XCTAssertEqual(sub, ColorValue(r: 0, g: 1, b: 1))
    }

    func testAssembleHandlesEqualComponentColors() {
        var rng = SeededRNG(seed: 4)
        let same = ColorValue(r: 0.5, g: 0, b: 0)
        let other = ColorValue(r: 0, g: 0.5, b: 0)
        let r = gen.assemble(index: 0, d: 0.1, mode: .additive, isInversionRound: false, step: 0.25,
                             target: ColorValue(r: 1, g: 0, b: 0), components: (same, same),
                             distractor: other, rng: &rng)
        XCTAssertNotEqual(r.solutionPair.a, r.solutionPair.b, "equal components must map to two distinct slots")
        XCTAssertEqual(r.bubbles[r.solutionPair.a].color, same)
        XCTAssertEqual(r.bubbles[r.solutionPair.b].color, same)
    }

    private func assertValidSingleSolution(_ r: Round, mode: MixMode, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(r.bubbles.count, 3, file: file, line: line)
        XCTAssertEqual(r.mode, mode, file: file, line: line)
        var solving = 0
        for x in 0..<3 { for y in (x + 1)..<3 where r.isSolvedBy(x, y) { solving += 1 } }
        XCTAssertEqual(solving, 1, "exactly one solving pair", file: file, line: line)
        XCTAssertTrue(r.isSolvedBy(r.solutionPair.a, r.solutionPair.b), file: file, line: line)
    }
}
