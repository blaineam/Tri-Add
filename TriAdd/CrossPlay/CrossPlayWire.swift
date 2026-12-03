import Foundation
import TetherKit

/// Wire format of a Tri-Add cross-play lobby. Matches `Tether/web/public/app.js`:
///   host → all   `{k:"start", seed:"<u64 decimal>", sub:false, total:10}`
///   everyone     `{k:"result", index, total:<running score>, correct}`
/// Seeds cross the wire as decimal strings (JSON numbers lose u64 precision).
enum TriAddMsg: GameMessage, Equatable {
    case start(seed: String, sub: Bool, total: Int)
    case result(index: Int, total: Int, correct: Bool)
    /// A message kind this build does not know (forward compatibility).
    case unknown(String)

    private enum K: String, CodingKey { case k, seed, sub, total, index, correct }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        switch try c.decode(String.self, forKey: .k) {
        case "start":
            self = .start(seed: try c.decode(String.self, forKey: .seed),
                          sub: try c.decodeIfPresent(Bool.self, forKey: .sub) ?? false,
                          total: try c.decode(Int.self, forKey: .total))
        case "result":
            self = .result(index: try c.decode(Int.self, forKey: .index),
                           total: try c.decode(Int.self, forKey: .total),
                           correct: try c.decodeIfPresent(Bool.self, forKey: .correct) ?? false)
        case let other:
            self = .unknown(other)
        }
    }

    func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: K.self)
        switch self {
        case .start(let seed, let sub, let total):
            try c.encode("start", forKey: .k); try c.encode(seed, forKey: .seed)
            try c.encode(sub, forKey: .sub); try c.encode(total, forKey: .total)
        case .result(let index, let total, let correct):
            try c.encode("result", forKey: .k); try c.encode(index, forKey: .index)
            try c.encode(total, forKey: .total); try c.encode(correct, forKey: .correct)
        case .unknown(let k):
            try c.encode(k, forKey: .k)
        }
    }
}

/// A validated `start` message: a seed we can parse and a sane round count.
struct RaceSetup: Equatable {
    let seed: UInt64
    let subtractive: Bool
    let rounds: Int

    static let defaultRounds = 10

    /// nil when the seed is not a u64 decimal string. Round count is clamped to
    /// the engine's 1...30 range so a crafted message can't wedge a match.
    init?(seed: String, sub: Bool, total: Int) {
        guard let s = UInt64(seed) else { return nil }
        self.seed = s; subtractive = sub; rounds = min(30, max(1, total))
    }

    init(seed: UInt64, subtractive: Bool = false, rounds: Int = RaceSetup.defaultRounds) {
        self.seed = seed; self.subtractive = subtractive; self.rounds = rounds
    }

    var message: TriAddMsg { .start(seed: String(seed), sub: subtractive, total: rounds) }

    /// Same range the web host uses (`random * 2^52 * 4093 + 17`), always fits u64.
    static func random() -> RaceSetup {
        RaceSetup(seed: UInt64.random(in: 0..<(1 << 52)) &* 4093 &+ 17)
    }
}
