import Foundation

/// The musical character of the procedural soundtrack: tempo, key, scales,
/// chord movement, timbre and how loud the drums sit. The synthesis itself
/// (`ProceduralMusicPlayer.generateLoopSamples`) is shared; a style only swaps
/// these numbers, so every style keeps the same seamless-loop, intensity and
/// inversion behaviour. `synthwave` is the original free soundtrack, bit for
/// bit; the optional Look & Sound packs each bring one of the others.
struct MusicStyle: Equatable, Sendable {
    /// Tempo at zero difficulty, and how far it climbs at full difficulty.
    var bpmBase = 108.0
    var bpmSpan = 16.0
    /// Root note (MIDI). 57 = A3.
    var rootMidi = 57.0
    /// Pentatonic steps for the lead: normal play (minor) and inversion stages (major).
    var minorSteps: [Double] = [0, 3, 5, 7, 10]
    var majorSteps: [Double] = [0, 2, 4, 7, 9]
    /// Root movement per bar, in semitones.
    var minorProgression: [Double] = [0, 8, 3, 10]
    var majorProgression: [Double] = [0, 9, 5, 7]
    /// Brightness of each voice (number of partials).
    var bassHarmonics = 6
    var padHarmonics = 4
    var leadHarmonics = 4
    /// Odd partials only: a hollow, square-wave-like tone (the CRT pack).
    var oddHarmonicsOnly = false
    /// 0…1+ scalers for the drum kit and the lead arpeggio.
    var drumLevel = 1.0
    var leadLevel = 1.0

    /// The original soundtrack (free for everyone).
    static let synthwave = MusicStyle()

    /// Neon Night: faster and brighter, a higher root with an upward lilt.
    static let neon = MusicStyle(bpmBase: 118, bpmSpan: 18, rootMidi: 62,
                                 minorProgression: [0, 7, 3, 10], majorProgression: [0, 7, 9, 5],
                                 leadHarmonics: 6, leadLevel: 1.2)

    /// Pastel Dream: slow, major, soft: no minor menace, gentle drums, rounded tone.
    static let pastel = MusicStyle(bpmBase: 84, bpmSpan: 12, rootMidi: 60,
                                   minorSteps: [0, 2, 4, 7, 9], majorSteps: [0, 2, 4, 7, 9],
                                   minorProgression: [0, 9, 5, 7], majorProgression: [0, 9, 5, 7],
                                   bassHarmonics: 3, padHarmonics: 2, leadHarmonics: 2,
                                   drumLevel: 0.35, leadLevel: 0.9)

    /// Earth Tones: warm and unhurried, a low dorian-flavoured root.
    static let earth = MusicStyle(bpmBase: 92, bpmSpan: 12, rootMidi: 50,
                                  minorSteps: [0, 3, 5, 7, 9], majorSteps: [0, 2, 5, 7, 9],
                                  minorProgression: [0, 5, 3, 7], majorProgression: [0, 5, 7, 2],
                                  bassHarmonics: 4, padHarmonics: 3, leadHarmonics: 3,
                                  drumLevel: 0.6, leadLevel: 0.85)

    /// Retro CRT: hollow square-ish voices, chiptune-leaning, steady mid tempo.
    static let retro = MusicStyle(bpmBase: 104, bpmSpan: 12, rootMidi: 60,
                                  minorProgression: [0, 5, 7, 3], majorProgression: [0, 5, 7, 0],
                                  bassHarmonics: 7, padHarmonics: 5, leadHarmonics: 7,
                                  oddHarmonicsOnly: true, drumLevel: 0.8)
}
