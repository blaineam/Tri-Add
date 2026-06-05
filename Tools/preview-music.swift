#!/usr/bin/env swift
// Renders the procedural synthwave loop to a WAV so it can be auditioned without
// building the app. Mirrors ProceduralMusicPlayer.generateLoopSamples.
// Usage: swift Tools/preview-music.swift [intensity] [streak] [inverted] > out.wav
import Foundation

struct RNG { var s: UInt64; init(_ seed: UInt64){ s = seed == 0 ? 0x9E3779B97F4A7C15 : seed }
    mutating func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z = s
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) }
    mutating func unit() -> Double { Double(next() >> 11) * (1.0 / 9007199254740992.0) }
    mutating func dbl(_ a: Double, _ b: Double) -> Double { a + unit() * (b - a) } }

func render(sr: Double, frames: Int, intensity: Double, streak: Int, inverted: Bool, seed: UInt64) -> [Float] {
    var rng = RNG(seed); var out = [Float](repeating: 0, count: frames); let dur = Double(frames)/sr
    let targetBpm = 108.0 + intensity*16.0
    var totalBeats = (dur*targetBpm/60).rounded()/4; totalBeats = max(1, totalBeats).rounded()*4
    let beat = dur/totalBeats; let six = beat/4; let eighth = beat/2
    let minorScale: [Double] = [0,3,5,7,10]; let majorScale: [Double] = [0,2,4,7,9]
    let steps = inverted ? majorScale : minorScale; let third: Double = inverted ? 4 : 3
    let rootMidi = 57.0; let prog: [Double] = inverted ? [0,9,5,7] : [0,8,3,10]
    func midi(_ m: Double) -> Double { 440*pow(2,(m-69)/12) }
    func saw(_ f: Double, _ ph: Double, _ K: Int) -> Double { var v = 0.0
        for k in 1...K { let kk = Double(k); v += (sin(2 * .pi*f*kk*ph) + sin(2 * .pi*f*1.0045*kk*ph))/kk }; return v*0.25 }
    var rawNoise: [Double] = (0..<frames).map { _ in rng.dbl(-1,1) }
    var lp = 0.0; for i in 0..<frames { lp = lp*0.6 + rawNoise[i]*0.4; rawNoise[i] = lp }; let noise = rawNoise
    let numSix = Int(dur/six)+2
    let leadGate: [Bool] = (0..<numSix).map { _ in rng.unit() < (0.4+0.45*intensity) }
    let bassOctave: [Double] = (0..<numSix).map { _ in rng.unit() < 0.25 ? 12 : 0 }
    let shimmer = streak >= 5; let leadAmp = 0.09 + 0.1*intensity
    let subF = max(1, (midi(rootMidi-24)*dur).rounded())/dur
    for i in 0..<frames { let time = Double(i)/sr; var s = 0.0
        let beatIdx = Int(time/beat); let beatPhase = time - Double(beatIdx)*beat
        let bar = beatIdx/4; let barPhase = time - Double(bar*4)*beat; let root = rootMidi + prog[bar % prog.count]
        let k = beatPhase; s += sin(2 * .pi*(45+75*exp(-k*38))*k)*exp(-k*12)*0.9
        if beatIdx % 2 == 1 { let env = exp(-beatPhase*22); s += (noise[i]*0.45 + sin(2 * .pi*180*beatPhase)*0.3)*env*0.45 }
        let eIdx = Int(time/eighth); let ePhase = time - Double(eIdx)*eighth
        let hatDecay = (eIdx % 2 == 1) ? 26.0 : 70.0; s += noise[i]*exp(-ePhase*hatDecay)*0.10
        let sIdx = Int(time/six); let sPhase = time - Double(sIdx)*six
        let bOct = sIdx < bassOctave.count ? bassOctave[sIdx] : 0; let bassF = midi(root-12+bOct)
        let bEnv = (1-exp(-sPhase*120))*exp(-sPhase*9); s += saw(bassF, sPhase, 6)*bEnv*0.5
        let padEnv = (1-exp(-barPhase*2.2))*0.5
        s += saw(midi(root), barPhase, 4)*padEnv*0.05
        s += saw(midi(root+third), barPhase, 4)*padEnv*0.045
        s += saw(midi(root+7), barPhase, 4)*padEnv*0.045
        if sIdx < leadGate.count, leadGate[sIdx] { let stepN = steps[(sIdx+sIdx/5) % steps.count]
            let oct = Double((sIdx/8)%2)*12; let lf = midi(root+stepN+12+oct)
            let lEnv = (1-exp(-sPhase*80))*exp(-sPhase*11); s += saw(lf, sPhase, 4)*lEnv*leadAmp
            if shimmer { s += sin(2 * .pi*lf*2*sPhase)*lEnv*0.04 } }
        s += sin(2 * .pi*subF*time)*0.04
        let fadeFrames = Int(sr*0.004)
        if i >= frames - fadeFrames { s *= Double(frames - i)/Double(fadeFrames) }
        out[i] = Float(tanh(s*0.8)) }
    return out
}

let args = CommandLine.arguments
let intensity = args.count > 1 ? Double(args[1]) ?? 0.3 : 0.3
let streak = args.count > 2 ? Int(args[2]) ?? 0 : 0
let inverted = args.count > 3 ? (args[3] == "1" || args[3] == "true") : false
let sr = 44100.0
// Render ONE 12s loop, then concatenate it 3× — exactly what the app does with
// the native `.loops` option — so the wrap points expose any seam/gap.
let frames1 = Int(sr * 12)
let oneLoop = render(sr: sr, frames: frames1, intensity: intensity, streak: streak, inverted: inverted, seed: 0x7A1DADD0)
var samples = oneLoop + oneLoop + oneLoop

var peak: Float = 0; var sum: Double = 0
for v in samples { peak = max(peak, abs(v)); sum += Double(v*v) }
let wrap = abs(oneLoop[oneLoop.count - 1] - oneLoop[0])   // discontinuity at the loop wrap
FileHandle.standardError.write("peak=\(peak)  rms=\(sqrt(sum/Double(samples.count)))  bpm≈\(108+intensity*16)  loopWrapDelta=\(wrap)\n".data(using: .utf8)!)

// WAV (16-bit PCM mono)
func le32(_ v: UInt32) -> [UInt8] { [UInt8(v & 0xff), UInt8((v>>8)&0xff), UInt8((v>>16)&0xff), UInt8((v>>24)&0xff)] }
func le16(_ v: UInt16) -> [UInt8] { [UInt8(v & 0xff), UInt8((v>>8)&0xff)] }
let dataBytes = samples.count * 2
var wav = [UInt8](); wav += Array("RIFF".utf8); wav += le32(UInt32(36+dataBytes)); wav += Array("WAVE".utf8)
wav += Array("fmt ".utf8); wav += le32(16); wav += le16(1); wav += le16(1)
wav += le32(UInt32(sr)); wav += le32(UInt32(sr)*2); wav += le16(2); wav += le16(16)
wav += Array("data".utf8); wav += le32(UInt32(dataBytes))
for v in samples { let i = Int16(max(-1, min(1, v)) * 32767); wav += le16(UInt16(bitPattern: i)) }
FileHandle.standardOutput.write(Data(wav))
