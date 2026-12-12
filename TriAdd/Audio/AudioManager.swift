import Foundation
@preconcurrency import AVFoundation
import TriAddCore

/// Owns the AVAudioEngine, drives procedural music + SFX. Held once in the
/// SwiftUI environment. Mirrors the sibling games' approach: one engine, a
/// pre-attached SFX player pool (no graph mutation at play time), SFX buffers
/// prewarmed off-main, rebuild on configuration change.
@MainActor
final class AudioManager: ObservableObject {

    private let engine = AVAudioEngine()
    private let mainMixer: AVAudioMixerNode
    private var musicPlayer: ProceduralMusicPlayer?
    private(set) var sfxPlayers: [AVAudioPlayerNode] = []
    private(set) var sfxFormat: AVAudioFormat?
    private var nextSFXIndex = 0
    private static let sfxPoolSize = 4

    // Prewarmed SFX cache.
    private var cColorJoin: AVAudioPCMBuffer?
    private var cCorrect: AVAudioPCMBuffer?
    private var cPerfect: AVAudioPCMBuffer?
    private var cIncorrect: AVAudioPCMBuffer?
    private var cLifeGained: AVAudioPCMBuffer?
    private var cLifeLost: AVAudioPCMBuffer?
    private var cGlassBreak: AVAudioPCMBuffer?
    private var cMenuTap: AVAudioPCMBuffer?
    private var cInversion: AVAudioPCMBuffer?
    private var cLogo: AVAudioPCMBuffer?

    /// Sample rate the cache above was synthesised at. `buildSFXPool`
    /// re-runs the prewarm whenever the pool reconnects at a different
    /// rate — otherwise every cached buffer would fail `playOneShot`'s
    /// format check after a route change and the game would go silent.
    private(set) var cachedSFXRate: Double = 0

    @Published var musicEnabled: Bool {
        didSet {
            SharedDefaults.resolved.set(musicEnabled, forKey: SharedDefaults.kMusicEnabled)
            if musicEnabled { startAmbient() } else { musicPlayer?.stop() }
        }
    }
    @Published var sfxEnabled: Bool {
        didSet { SharedDefaults.resolved.set(sfxEnabled, forKey: SharedDefaults.kSFXEnabled) }
    }

    init() {
        let d = SharedDefaults.resolved
        self.musicEnabled = (d.object(forKey: SharedDefaults.kMusicEnabled) as? Bool) ?? true
        self.sfxEnabled = (d.object(forKey: SharedDefaults.kSFXEnabled) as? Bool) ?? true
        self.mainMixer = engine.mainMixerNode
        configureSession()
        buildSFXPool()
        NotificationCenter.default.addObserver(
            self, selector: #selector(handleEngineConfigChange),
            name: .AVAudioEngineConfigurationChange, object: engine)
        // The SFX cache prewarm is kicked off by `buildSFXPool` above, and
        // again whenever the pool reconnects at a different rate.
    }

    private func configureSession() {
        // UI-test mode never activates the audio session or plays anything.
        guard !UITestMode.isActive else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
        } catch { /* non-fatal: game plays silently */ }
    }

    private func buildSFXPool() {
        buildSFXPool(connecting: engine.outputNode.outputFormat(forBus: 0))
    }

    /// Connects the pool with `format`. With a format the engine would
    /// reject (0 Hz / 0 channels: no output hardware at the moment) the
    /// pool is left empty rather than aborting the process — the crash
    /// this guards against is described on `isUsableForConnection`.
    func buildSFXPool(connecting format: AVAudioFormat) {
        guard format.isUsableForConnection else {
            sfxFormat = nil
            return
        }
        sfxFormat = format
        for _ in 0..<Self.sfxPoolSize {
            let p = AVAudioPlayerNode()
            engine.attach(p)
            engine.connect(p, to: mainMixer, format: format)
            sfxPlayers.append(p)
        }
        // The cache must match the connection rate (see `cachedSFXRate`).
        if format.sampleRate != cachedSFXRate { prewarmSFXCache() }
    }

    var sfxSampleRate: Double {
        if let rate = sfxFormat?.sampleRate, rate > 0 { return rate }
        let live = engine.outputNode.outputFormat(forBus: 0).sampleRate
        return live > 0 ? live : 44_100
    }

    /// Build the pool if an earlier attempt found no usable output format.
    /// Cheap no-op while the pool exists.
    func ensureSFXPool() {
        guard sfxPlayers.isEmpty else { return }
        buildSFXPool()
    }

    private func prewarmSFXCache() {
        let rate = sfxSampleRate
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let colorJoin = SFXGenerator.colorJoin(sampleRate: rate)
            let correct = SFXGenerator.correct(exact: false, sampleRate: rate)
            let perfect = SFXGenerator.correct(exact: true, sampleRate: rate)
            let incorrect = SFXGenerator.incorrect(sampleRate: rate)
            let lifeGained = SFXGenerator.lifeGained(sampleRate: rate)
            let lifeLost = SFXGenerator.lifeLost(sampleRate: rate)
            let glassBreak = SFXGenerator.glassBreak(sampleRate: rate)
            let menuTap = SFXGenerator.menuTap(sampleRate: rate)
            let inversion = SFXGenerator.inversionStinger(sampleRate: rate)
            let logo = SFXGenerator.logo(sampleRate: rate)
            DispatchQueue.main.async {
                guard let self else { return }
                // A later rebuild may have reconnected the pool at another rate; that
                // rebuild's own prewarm lands instead of this stale one.
                guard rate == (self.sfxFormat?.sampleRate ?? rate) else { return }
                self.cachedSFXRate = rate
                self.cColorJoin = colorJoin
                self.cCorrect = correct
                self.cPerfect = perfect
                self.cIncorrect = incorrect
                self.cLifeGained = lifeGained
                self.cLifeLost = lifeLost
                self.cGlassBreak = glassBreak
                self.cMenuTap = menuTap
                self.cInversion = inversion
                self.cLogo = logo
            }
        }
    }

    @objc nonisolated private func handleEngineConfigChange(_ note: Notification) {
        Task { @MainActor in self.rebuildSFXPoolAfterConfigChange() }
    }

    /// Rebuild the pool against the engine's current output format. The
    /// handler hops to the main actor, so rebuilds never interleave with
    /// each other or with SFX playback. If the output node reports no
    /// usable format right now (backgrounded, mid route change) the pool is
    /// left empty and rebuilt lazily (`ensureSFXPool`).
    private func rebuildSFXPoolAfterConfigChange() {
        rebuildSFXPool(connecting: engine.outputNode.outputFormat(forBus: 0))
    }

    /// The config-change rebuild with the hardware format passed in, so a
    /// test can drive it with whatever the output node might report.
    func rebuildSFXPool(connecting format: AVAudioFormat) {
        for p in sfxPlayers { if p.isPlaying { p.stop() }; engine.detach(p) }
        sfxPlayers.removeAll()
        sfxFormat = nil
        buildSFXPool(connecting: format)
    }

    // MARK: Music

    func startAmbient() {
        guard musicEnabled, !UITestMode.isActive else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        if !engine.isRunning { do { try engine.start() } catch { return } }
        if musicPlayer == nil {
            // nil while the output node has no usable format (see
            // `isUsableForConnection`); the next startAmbient retries.
            guard let player = ProceduralMusicPlayer(engine: engine, mixer: mainMixer) else { return }
            player.setStyle(musicStyle)
            musicPlayer = player
        }
        musicPlayer?.start()
    }

    func stopAmbient() { musicPlayer?.stop() }

    /// The soundtrack's character: the free synthwave, or the sound of an owned
    /// Look & Sound pack. Applied at the next loop boundary, never mid-loop.
    private(set) var musicStyle: MusicStyle = .synthwave

    func setMusicStyle(_ style: MusicStyle) {
        guard style != musicStyle else { return }
        musicStyle = style
        musicPlayer?.setStyle(style)
    }

    // MARK: App lifecycle

    /// Called when the app leaves the foreground — stop the music, pause the
    /// engine, and deactivate the audio session so nothing bleeds into the
    /// background or keeps the SFX graph live.
    func suspend() {
        musicPlayer?.stop()
        for p in sfxPlayers where p.isPlaying { p.stop() }
        if engine.isRunning { engine.pause() }
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    /// Called when the app returns to the foreground — reactivate and resume
    /// ambient music if it's enabled. Resets the music player so a fresh loop is
    /// scheduled (the old one was stopped on suspend).
    func resume() {
        guard !UITestMode.isActive else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        if !engine.isRunning { try? engine.start() }
        // A config change that fired in the background may have found no
        // output hardware and left the pool empty; the hardware is back now.
        ensureSFXPool()
        if musicEnabled {
            musicPlayer?.stop()
            startAmbient()
        }
    }

    // MARK: Feedback bridge

    /// Translate engine feedback into music control + SFX. Called by the game
    /// view as it observes the session's events.
    func handle(_ event: FeedbackEvent) {
        switch event {
        case .roundPresented(let round):
            musicPlayer?.setIntensity(round.d)
        case .correct(let exact, let streak):
            musicPlayer?.setStreak(streak)
            play(exact ? cPerfect : cCorrect, fallback: { SFXGenerator.correct(exact: exact, sampleRate: $0) })
        case .leveledUp:
            break
        case .incorrect:
            musicPlayer?.setStreak(0)
            play(cIncorrect, fallback: { SFXGenerator.incorrect(sampleRate: $0) })
        case .lifeGained:
            play(cLifeGained, fallback: { SFXGenerator.lifeGained(sampleRate: $0) })
        case .lifeLost:
            // The iconic original "glass break" shatter on losing a life.
            play(cGlassBreak, fallback: { SFXGenerator.glassBreak(sampleRate: $0) })
        case .inversionBegan(let to), .inversionEnded(let to):
            musicPlayer?.setInverted(to == .subtractive)
            play(cInversion, fallback: { SFXGenerator.inversionStinger(sampleRate: $0) })
        case .difficultyMilestone(let d):
            musicPlayer?.setIntensity(d)
        case .gameOver:
            musicPlayer?.setStreak(0)
            musicPlayer?.setInverted(false)
            musicPlayer?.setIntensity(0)
        }
    }

    func playColorJoin() { play(cColorJoin, fallback: { SFXGenerator.colorJoin(sampleRate: $0) }) }
    func playMenuTap() { play(cMenuTap, fallback: { SFXGenerator.menuTap(sampleRate: $0) }) }
    func playLogo() { play(cLogo, fallback: { SFXGenerator.logo(sampleRate: $0) }) }

    // MARK: SFX playback

    private func play(_ cached: AVAudioPCMBuffer?, fallback: (Double) -> AVAudioPCMBuffer) {
        guard sfxEnabled, !UITestMode.isActive else { return }
        let buffer = cached ?? fallback(sfxSampleRate)
        playOneShot(buffer)
    }

    private func playOneShot(_ buffer: AVAudioPCMBuffer) {
        if !engine.isRunning { do { try engine.start() } catch { return } }
        ensureSFXPool()
        guard !sfxPlayers.isEmpty else { return }
        if let want = sfxFormat,
           buffer.format.sampleRate != want.sampleRate
            || buffer.format.channelCount != want.channelCount { return }
        let player = sfxPlayers[nextSFXIndex]
        nextSFXIndex = (nextSFXIndex + 1) % sfxPlayers.count
        if player.isPlaying { player.stop() }
        player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        player.play()
    }
}
