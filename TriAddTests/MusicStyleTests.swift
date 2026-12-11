import XCTest
@testable import Tri_Add

final class MusicStyleTests: XCTestCase {
    private let sr = 8_000.0
    private func loop(_ style: MusicStyle, inverted: Bool = false) -> [Float] {
        ProceduralMusicPlayer.generateLoopSamples(sampleRate: sr, frames: 8_000 * 3, intensity: 0.3, streak: 0,
                                                  inverted: inverted, seed: 0x7A1D, style: style)
    }

    func testDefaultStyleIsTheOriginalSynthwave() {
        let a = ProceduralMusicPlayer.generateLoopSamples(sampleRate: sr, frames: 8_000 * 3, intensity: 0.3,
                                                          streak: 0, inverted: false, seed: 0x7A1D)
        XCTAssertEqual(a, loop(.synthwave), "the free soundtrack is unchanged")
    }

    func testEveryStyleIsAudibleBoundedAndDeterministic() {
        for style in [MusicStyle.neon, .pastel, .earth, .retro] {
            for inverted in [false, true] {
                let a = loop(style, inverted: inverted)
                XCTAssertEqual(a, loop(style, inverted: inverted))
                XCTAssertFalse(a.contains { !$0.isFinite })
                XCTAssertLessThanOrEqual(a.map(abs).max() ?? 0, 1)
                XCTAssertGreaterThan(a.map(abs).max() ?? 0, 0.01)
            }
        }
    }

    func testStylesSoundDifferentFromEachOther() {
        let loops = [MusicStyle.synthwave, .neon, .pastel, .earth, .retro].map { loop($0) }
        for (i, a) in loops.enumerated() { for b in loops[(i + 1)...] { XCTAssertNotEqual(a, b) } }
    }

    func testPastelDrumsAreQuieterThanSynthwave() {
        func energy(_ s: [Float]) -> Double { s.reduce(0) { $0 + Double($1 * $1) } }
        XCTAssertLessThan(energy(loop(.pastel)), energy(loop(.synthwave)))
    }
}
