import XCTest
import AVFoundation
import TriAddCore
@testable import Tri_Add

/// `AudioManager` + `ProceduralMusicPlayer` against a real (simulator) engine.
/// Nothing asserts on audible output — the checks are on persisted toggles,
/// state transitions that must never crash, and the music renderer's hand-off.
@MainActor
final class AudioManagerTests: XCTestCase {

    private var savedMusic: Any?
    private var savedSFX: Any?

    override func setUp() async throws {
        let d = SharedDefaults.resolved
        savedMusic = d.object(forKey: SharedDefaults.kMusicEnabled)
        savedSFX = d.object(forKey: SharedDefaults.kSFXEnabled)
    }

    override func tearDown() async throws {
        let audio = ViewHost.audio
        audio.stopAmbient()
        let d = SharedDefaults.resolved
        for (key, value) in [(SharedDefaults.kMusicEnabled, savedMusic), (SharedDefaults.kSFXEnabled, savedSFX)] {
            if let value { d.set(value, forKey: key) } else { d.removeObject(forKey: key) }
        }
    }

    private func round() -> Round {
        var rng = SeededRNG(seed: 21)
        return RoundGenerator().makeRound(index: 0, d: 0.5, mode: .additive, isInversionRound: false, rng: &rng)
    }

    func testTogglesPersistToSharedDefaults() {
        let audio = ViewHost.audio
        audio.sfxEnabled = false
        XCTAssertEqual(SharedDefaults.resolved.object(forKey: SharedDefaults.kSFXEnabled) as? Bool, false)
        audio.sfxEnabled = true
        XCTAssertEqual(SharedDefaults.resolved.object(forKey: SharedDefaults.kSFXEnabled) as? Bool, true)
        audio.musicEnabled = false
        XCTAssertEqual(SharedDefaults.resolved.object(forKey: SharedDefaults.kMusicEnabled) as? Bool, false)
        audio.musicEnabled = true      // turning music on starts the ambient bed
        XCTAssertEqual(SharedDefaults.resolved.object(forKey: SharedDefaults.kMusicEnabled) as? Bool, true)
        audio.musicEnabled = false     // ...and off stops it
    }

    func testEveryFeedbackEventIsHandledWithMusicOnAndOff() {
        let audio = ViewHost.audio
        let events: [FeedbackEvent] = [
            .roundPresented(round()),
            .correct(exact: true, streak: 6), .correct(exact: false, streak: 1),
            .leveledUp(level: 2), .incorrect(livesRemaining: 2),
            .lifeGained(reason: .streak5, total: 4), .lifeLost(total: 2),
            .inversionBegan(to: .subtractive), .inversionEnded(to: .additive),
            .difficultyMilestone(d: 0.5),
            .gameOver(finalScore: 10, level: 2, maxD: 0.2),
        ]
        for musicOn in [false, true] {
            audio.musicEnabled = musicOn
            for e in events { audio.handle(e) }
        }
        audio.sfxEnabled = false
        for e in events { audio.handle(e) }
        audio.playColorJoin(); audio.playMenuTap(); audio.playLogo()
        audio.sfxEnabled = true
        audio.playColorJoin(); audio.playMenuTap(); audio.playLogo()
        // More plays than the 4-voice pool, to wrap the round-robin.
        for _ in 0..<9 { audio.playMenuTap() }
    }

    func testSuspendAndResumeAreSafeInAnyOrder() {
        let audio = ViewHost.audio
        audio.musicEnabled = false
        audio.suspend()
        audio.suspend()
        audio.resume()                 // music off: engine restarts but no music
        audio.musicEnabled = true
        audio.resume()                 // music on: ambient restarts
        audio.suspend()
        audio.stopAmbient()
        audio.stopAmbient()
    }

    // MARK: - SFX pool across AVAudioEngineConfigurationChange
    //
    // Ridgeshot 1.3.5's App Store crash (same AudioManager code; iPad, iOS
    // 27.0.1, app backgrounded): a configuration change fired while no
    // output hardware was available, `outputNode.outputFormat(forBus:)`
    // reported 0 Hz / 0 channels, and `buildSFXPool` handed that to
    // `connect(_:to:format:)` — "required condition is false:
    // IsFormatSampleRateAndChannelCountValid(format)", an NSException,
    // so SIGABRT.

    /// What the output node reports with no output device: 0 Hz, 0 channels.
    private var noHardwareFormat: AVAudioFormat { AVAudioFormat() }

    func testConfigChangeWithNoOutputHardwareDoesNotAbort() {
        let audio = AudioManager()
        XCTAssertFalse(audio.sfxPlayers.isEmpty, "pool built at init")

        // Before the fix this line raised the NSException from the report.
        audio.rebuildSFXPool(connecting: noHardwareFormat)

        XCTAssertTrue(audio.sfxPlayers.isEmpty,
                      "no pool can be connected while the hardware format is unusable")
        XCTAssertNil(audio.sfxFormat)
        XCTAssertGreaterThan(audio.sfxSampleRate, 0, "SFX synthesis never runs at 0 Hz")
    }

    func testPoolComesBackOnTheNextUsableConfigChange() throws {
        let audio = AudioManager()
        audio.rebuildSFXPool(connecting: noHardwareFormat)
        XCTAssertTrue(audio.sfxPlayers.isEmpty)

        let fortyEight = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2))
        audio.rebuildSFXPool(connecting: fortyEight)

        XCTAssertFalse(audio.sfxPlayers.isEmpty)
        XCTAssertEqual(audio.sfxSampleRate, 48_000)
    }

    func testEmptyPoolIsRebuiltLazilyFromTheLiveFormat() {
        let audio = AudioManager()
        audio.rebuildSFXPool(connecting: noHardwareFormat)
        XCTAssertTrue(audio.sfxPlayers.isEmpty)

        // The simulator's output node reports a usable format, so the
        // deferred rebuild (next SFX / next foreground) succeeds.
        audio.ensureSFXPool()

        XCTAssertFalse(audio.sfxPlayers.isEmpty)
        XCTAssertNotNil(audio.sfxFormat)
    }

    func testCacheIsResynthesisedWhenThePoolReconnectsAtANewRate() {
        let audio = AudioManager()
        // Whichever rate the simulator runs at, reconnect at the other one.
        let newRate: Double = audio.sfxSampleRate == 48_000 ? 44_100 : 48_000
        audio.rebuildSFXPool(connecting: AVAudioFormat(standardFormatWithSampleRate: newRate, channels: 2)!)

        let deadline = Date().addingTimeInterval(20)
        while audio.cachedSFXRate != newRate && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        XCTAssertEqual(audio.cachedSFXRate, newRate,
                       "SFX buffers are re-synthesised at the pool's new connection rate, so they still pass the format check")
    }

    func testUsableForConnectionPolicy() throws {
        XCTAssertFalse(noHardwareFormat.isUsableForConnection)
        XCTAssertTrue(try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)).isUsableForConnection)
        XCTAssertTrue(try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)).isUsableForConnection)
    }
}

@MainActor
final class ProceduralMusicPlayerTests: XCTestCase {

    /// Offline manual-rendering engine: no hardware, fully deterministic.
    private func makeEngine() throws -> AVAudioEngine {
        let engine = AVAudioEngine()
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 8_000, channels: 2))
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 512)
        _ = engine.mainMixerNode
        return engine
    }

    func testStartRendersOneLoopAndStopResetsIt() throws {
        let engine = try makeEngine()
        let player = try XCTUnwrap(ProceduralMusicPlayer(engine: engine, mixer: engine.mainMixerNode))
        XCTAssertFalse(player.hasBuffer)
        player.start()
        player.start()   // idempotent
        ViewHost.pump(limit: 30) { player.hasBuffer }
        XCTAssertTrue(player.hasBuffer, "the first loop is synthesized and scheduled")
        player.stop()
        XCTAssertFalse(player.hasBuffer, "stop discards the loop so a restart renders fresh")
    }

    func testControlChangesAfterStartTriggerAReRenderWithoutCrashing() throws {
        let engine = try makeEngine()
        let player = try XCTUnwrap(ProceduralMusicPlayer(engine: engine, mixer: engine.mainMixerNode))
        // Before start the setters are inert.
        player.setIntensity(0.9); player.setStreak(7); player.setInverted(true)
        XCTAssertFalse(player.hasBuffer)
        player.start()
        ViewHost.pump(limit: 30) { player.hasBuffer }
        XCTAssertTrue(player.hasBuffer)
        // Out-of-range values clamp; changing a musical bucket queues a re-render.
        player.setIntensity(5); player.setIntensity(-3); player.setIntensity(0.1)
        player.setStreak(-4); player.setStreak(6); player.setInverted(false)
        ViewHost.pump(limit: 0.3) { false }
        XCTAssertTrue(player.hasBuffer)
        player.stop()
    }
}
