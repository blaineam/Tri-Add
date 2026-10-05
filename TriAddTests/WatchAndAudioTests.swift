import XCTest
import AVFoundation
import SwiftUI
import TriAddCore
@testable import Tri_Add

/// Watch best-score persistence + tap-to-pair (TriAddWatch/WatchBestScore.swift,
/// compiled into this bundle like PairDragModel).
final class WatchBestScoreTests: XCTestCase {

    func testKeysMatchTheSharedAppGroupKeys() {
        // The watch writes the same App Group keys the phone app reads.
        XCTAssertEqual(WatchBestScore.bestScoreKey, SharedDefaults.kBestScore)
        XCTAssertEqual(WatchBestScore.bestLevelKey, SharedDefaults.kBestLevel)
    }

    func testOnlyHigherScoreAndLevelOverwrite() {
        let d = makeIsolatedDefaults()
        WatchBestScore.commit(score: 800, level: 9, to: d)
        XCTAssertEqual(d.integer(forKey: SharedDefaults.kBestScore), 800)
        XCTAssertEqual(d.integer(forKey: SharedDefaults.kBestLevel), 9)
        WatchBestScore.commit(score: 300, level: 4, to: d)
        XCTAssertEqual(d.integer(forKey: SharedDefaults.kBestScore), 800, "a worse game never overwrites")
        XCTAssertEqual(d.integer(forKey: SharedDefaults.kBestLevel), 9)
        WatchBestScore.commit(score: 500, level: 15, to: d)
        XCTAssertEqual(d.integer(forKey: SharedDefaults.kBestScore), 800)
        XCTAssertEqual(d.integer(forKey: SharedDefaults.kBestLevel), 15, "score and level are independent bests")
    }

    @MainActor
    func testWatchBestIsVisibleToThePhoneStore() {
        let d = makeIsolatedDefaults()
        WatchBestScore.commit(score: 1_234, level: 20, to: d)
        let store = GameStore(defaults: d, standard: makeIsolatedDefaults())
        XCTAssertEqual(store.bestScore, 1_234)
        XCTAssertEqual(store.bestLevel, 20)
    }

    func testTapPairSelection() {
        var t = TapPairSelection()
        XCTAssertEqual(t.pick(2), .selectedFirst(2))
        XCTAssertEqual(t.firstPick, 2)
        XCTAssertEqual(t.pick(2), .deselected, "tapping the same bubble again deselects")
        XCTAssertNil(t.firstPick)
        XCTAssertEqual(t.pick(0), .selectedFirst(0))
        XCTAssertEqual(t.pick(1), .pair(0, 1))
        XCTAssertNil(t.firstPick, "a submitted pair clears the selection")
        XCTAssertEqual(t.pick(1), .selectedFirst(1))
        t.reset()
        XCTAssertEqual(t.pick(2), .selectedFirst(2), "reset (e.g. a drag began) drops the pending pick")
    }
}

/// Procedural audio: synthesized SFX buffers and the music loop renderer.
final class AudioSynthesisTests: XCTestCase {

    private func samples(_ buf: AVAudioPCMBuffer) -> [Float] {
        guard let ch = buf.floatChannelData else { return [] }
        return Array(UnsafeBufferPointer(start: ch[0], count: Int(buf.frameLength)))
    }

    func testEverySFXBufferIsStereoBoundedFiniteAndAudible() {
        let sr = 44_100.0
        let effects: [(String, AVAudioPCMBuffer, Double)] = [
            ("colorJoin", SFXGenerator.colorJoin(sampleRate: sr), 0.22),
            ("correct", SFXGenerator.correct(exact: false, sampleRate: sr), 0.085 * 3 + 0.12),
            ("correctExact", SFXGenerator.correct(exact: true, sampleRate: sr), 0.085 * 4 + 0.12),
            ("incorrect", SFXGenerator.incorrect(sampleRate: sr), 0.3),
            ("lifeGained", SFXGenerator.lifeGained(sampleRate: sr), 0.4),
            ("lifeLost", SFXGenerator.lifeLost(sampleRate: sr), -1),
            ("glassBreak", SFXGenerator.glassBreak(sampleRate: sr), -1),
            ("menuTap", SFXGenerator.menuTap(sampleRate: sr), -1),
            ("logo", SFXGenerator.logo(sampleRate: sr), -1),
            ("inversionStinger", SFXGenerator.inversionStinger(sampleRate: sr), -1),
        ]
        for (name, buf, seconds) in effects {
            XCTAssertEqual(buf.format.channelCount, 2, name)
            XCTAssertEqual(buf.format.sampleRate, sr, name)
            XCTAssertGreaterThan(buf.frameLength, 0, name)
            if seconds > 0 {
                XCTAssertEqual(Int(buf.frameLength), Int(sr * seconds), "\(name) duration")
            }
            let s = samples(buf)
            XCTAssertFalse(s.contains { !$0.isFinite }, "\(name) has NaN/inf")
            XCTAssertLessThanOrEqual(s.map(abs).max() ?? 0, 1, "\(name) clips")
            XCTAssertGreaterThan(s.map(abs).max() ?? 0, 0.05, "\(name) is silent")
            if let ch = buf.floatChannelData {
                XCTAssertEqual(ch[1][Int(buf.frameLength) / 2], ch[0][Int(buf.frameLength) / 2], "\(name) L/R")
            }
        }
        XCTAssertGreaterThan(SFXGenerator.correct(exact: true, sampleRate: sr).frameLength,
                             SFXGenerator.correct(exact: false, sampleRate: sr).frameLength,
                             "a perfect mix plays the longer four-note arpeggio")
    }

    func testSFXDurationScalesWithSampleRate() {
        XCTAssertEqual(SFXGenerator.colorJoin(sampleRate: 48_000).frameLength,
                       AVAudioFrameCount(48_000 * 0.22))
    }

    func testMusicLoopIsDeterministicBoundedAndModeDependent() {
        let sr = 8_000.0, frames = 8_000 * 3
        let a = ProceduralMusicPlayer.generateLoopSamples(sampleRate: sr, frames: frames, intensity: 0.3,
                                                          streak: 0, inverted: false, seed: 0x7A1D)
        let b = ProceduralMusicPlayer.generateLoopSamples(sampleRate: sr, frames: frames, intensity: 0.3,
                                                          streak: 0, inverted: false, seed: 0x7A1D)
        XCTAssertEqual(a.count, frames)
        XCTAssertEqual(a, b, "same inputs render the same loop")
        XCTAssertFalse(a.contains { !$0.isFinite })
        XCTAssertLessThanOrEqual(a.map(abs).max() ?? 0, 1)
        XCTAssertGreaterThan(a.map(abs).max() ?? 0, 0.01, "the loop is audible")
        let inverted = ProceduralMusicPlayer.generateLoopSamples(sampleRate: sr, frames: frames, intensity: 0.3,
                                                                 streak: 0, inverted: true, seed: 0x7A1D)
        XCTAssertNotEqual(a, inverted, "an inversion stage changes the music (minor → major)")
    }
}

final class ContrastColorTests: XCTestCase {
    func testReadableForegroundPicksBlackOnLightAndWhiteOnDark() {
        XCTAssertEqual(Color.bestForeground(on: .white), .black)
        XCTAssertEqual(Color.bestForeground(on: ColorValue(r: 1, g: 1, b: 0)), .black, "yellow is light")
        XCTAssertEqual(Color.bestForeground(on: .black), .white)
        XCTAssertEqual(Color.bestForeground(on: ColorValue(r: 0, g: 0, b: 1)), .white, "blue is dark")
        XCTAssertEqual(Color.bestForeground(on: ColorValue(r: 1, g: 0, b: 0)), .white, "red (lum 0.299)")
        XCTAssertEqual(Color.bestForeground(on: ColorValue(r: 0, g: 1, b: 0)), .white,
                       "pure green (lum 0.587) sits just under the 0.62 threshold")
        XCTAssertEqual(Color.bestForeground(on: ColorValue(r: 0, g: 1, b: 1)), .black, "cyan (lum 0.701)")
    }
}
