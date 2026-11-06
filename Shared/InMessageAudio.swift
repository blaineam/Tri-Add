import Foundation
@preconcurrency import AVFoundation

/// Lightweight SFX engine for the iMessage extension. Mirrors the main app's
/// `AudioManager` SFX path (cached buffer pool, no per-shot graph mutation,
/// prewarm off-main) but skips the procedural music — the bubble's audio
/// session is too fragile to host a long background synth loop.
///
/// iMessage audio constraints: the host Messages app owns the session, so we
/// use `.ambient` + `.mixWithOthers` (never aggressive categories that steal
/// foreground audio) and play SFX at low priority over whatever else is going.
/// Buffer scheduling must match the engine's connection format — same prewarm
/// discipline as the app.
@MainActor
final class InMessageAudio {

    private let engine = AVAudioEngine()
    private let mixer: AVAudioMixerNode
    private var players: [AVAudioPlayerNode] = []
    private var sfxFormat: AVAudioFormat?
    /// Sample rate the cache was synthesised at; `buildPool` re-runs the
    /// prewarm when the pool connects at a different rate (same reason as
    /// `AudioManager.cachedSFXRate`).
    private var cachedRate: Double = 0
    private var nextPlayer = 0
    private static let poolSize = 4

    private var cColorJoin: AVAudioPCMBuffer?
    private var cCorrect: AVAudioPCMBuffer?
    private var cPerfect: AVAudioPCMBuffer?
    private var cIncorrect: AVAudioPCMBuffer?
    private var cLifeGained: AVAudioPCMBuffer?
    private var cMenuTap: AVAudioPCMBuffer?

    /// Test seam: invoked on the main actor once the SFX buffer cache is filled.
    var onPrewarmed: (() -> Void)?

    /// Frame counts of the six cached SFX buffers (color-join, correct,
    /// perfect, incorrect, life-gained, menu-tap); 0 for a buffer not built yet.
    var cachedFrameCounts: [Int] {
        [cColorJoin, cCorrect, cPerfect, cIncorrect, cLifeGained, cMenuTap].map { Int($0?.frameLength ?? 0) }
    }

    init() {
        self.mixer = engine.mainMixerNode
        configureSession()
        buildPool()   // also kicks off prewarmCache() once the pool is connected
    }

    deinit {
        let e = self.engine
        Task { @MainActor in if e.isRunning { e.stop() } }
    }

    private func configureSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
        } catch { /* non-fatal — plays silently */ }
    }

    /// Leaves the pool empty when the output node reports no usable
    /// format (no output hardware right now); `scheduleOneShot` retries.
    /// Connecting with that format would abort the extension — see
    /// `AVAudioFormat.isUsableForConnection`.
    private func buildPool() {
        guard players.isEmpty else { return }
        let format = engine.outputNode.outputFormat(forBus: 0)
        guard format.isUsableForConnection else {
            sfxFormat = nil
            return
        }
        sfxFormat = format
        for _ in 0..<Self.poolSize {
            let p = AVAudioPlayerNode()
            engine.attach(p)
            engine.connect(p, to: mixer, format: format)
            players.append(p)
        }
        if format.sampleRate != cachedRate { prewarmCache() }
    }

    private func prewarmCache() {
        let live = engine.outputNode.outputFormat(forBus: 0).sampleRate
        let rate = sfxFormat?.sampleRate ?? (live > 0 ? live : 44_100)
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let colorJoin = SFXGenerator.colorJoin(sampleRate: rate)
            let correct = SFXGenerator.correct(exact: false, sampleRate: rate)
            let perfect = SFXGenerator.correct(exact: true, sampleRate: rate)
            let incorrect = SFXGenerator.incorrect(sampleRate: rate)
            let lifeGained = SFXGenerator.lifeGained(sampleRate: rate)
            let menuTap = SFXGenerator.menuTap(sampleRate: rate)
            DispatchQueue.main.async {
                guard let self else { return }
                // A later rebuild may have reconnected the pool at another rate; that
                // rebuild's own prewarm lands instead of this stale one.
                guard rate == (self.sfxFormat?.sampleRate ?? rate) else { return }
                self.cachedRate = rate
                self.cColorJoin = colorJoin
                self.cCorrect = correct
                self.cPerfect = perfect
                self.cIncorrect = incorrect
                self.cLifeGained = lifeGained
                self.cMenuTap = menuTap
                self.onPrewarmed?()
            }
        }
    }

    // MARK: - Playback

    func playColorJoin() { schedule(cColorJoin) }
    func playCorrect(exact: Bool) { schedule(exact ? cPerfect : cCorrect) }
    func playIncorrect() { schedule(cIncorrect) }
    func playLifeGained() { schedule(cLifeGained) }
    func playMenuTap() { schedule(cMenuTap) }

    private func schedule(_ buffer: AVAudioPCMBuffer?) {
        guard let buffer else { return }
        if !engine.isRunning {
            do { try engine.start() } catch { return }
        }
        buildPool()   // no-op once built; retries after an unusable format
        guard !players.isEmpty else { return }
        if let want = sfxFormat,
           buffer.format.sampleRate != want.sampleRate
            || buffer.format.channelCount != want.channelCount { return }
        let player = players[nextPlayer]
        nextPlayer = (nextPlayer + 1) % players.count
        if player.isPlaying { player.stop() }
        player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        player.play()
    }
}
