import Foundation
import Observation

/// The live solo game. Owns the `GameState`, generates rounds, resolves the
/// player's selections, and emits `FeedbackEvent`s the UI/audio layers observe.
/// The only reference type / `@Observable` in the engine; everything it touches
/// is a `Sendable` value type, so all the decision logic stays pure and
/// testable.
@MainActor
@Observable
public final class GameSession {

    public private(set) var state: GameState
    public private(set) var current: Round?
    /// Last feedback event (for SwiftUI views that prefer observation over the
    /// `AsyncStream`).
    public private(set) var lastEvent: FeedbackEvent?

    private let curve: DifficultyCurve
    private let generator: RoundGenerator

    /// Event stream the view/audio layers consume.
    public let events: AsyncStream<FeedbackEvent>
    private let continuation: AsyncStream<FeedbackEvent>.Continuation

    private static let milestones: [Double] = [0.25, 0.5, 0.75, 0.9, 1.0]

    public init(seed: UInt64,
                baseMode: MixMode = .additive,
                curve: DifficultyCurve = DifficultyCurve(),
                today: Int? = nil) {
        self.curve = curve
        self.generator = RoundGenerator(curve: curve)
        let day = today ?? GameSession.dayNumber()
        self.state = GameState(baseMode: baseMode,
                               rng: SeededRNG(seed: seed),
                               seed: seed,
                               currentDay: day)
        var c: AsyncStream<FeedbackEvent>.Continuation!
        self.events = AsyncStream { c = $0 }
        self.continuation = c
    }

    /// Restore a persisted game.
    public init(restoring saved: GameState, curve: DifficultyCurve = DifficultyCurve()) {
        self.curve = curve
        self.generator = RoundGenerator(curve: curve)
        self.state = saved
        var c: AsyncStream<FeedbackEvent>.Continuation!
        self.events = AsyncStream { c = $0 }
        self.continuation = c
    }

    /// Begin (or resume) play by presenting the first round.
    public func start() {
        generateNextRound(flipAllowed: false)
    }

    /// The player committed a pair of board indices. Resolves the round,
    /// updates difficulty/lives/score, emits feedback, and advances (unless the
    /// game is over). Returns the `RoundResult` for achievement evaluation.
    @discardableResult
    public func submit(pair: BubblePair, elapsed: Double) -> RoundResult? {
        guard let round = current else { return nil }
        let correct = round.isSolvedBy(pair.a, pair.b)
        let exact = correct && MixEngine.isExact(round.bubbles[pair.a].color,
                                                 round.bubbles[pair.b].color,
                                                 target: round.target, mode: round.mode)
        let prevD = state.d
        var awarded = 0

        if correct {
            let newStreak = state.lives.streak + 1
            awarded = state.score.award(exact: exact, d: state.d, elapsed: elapsed,
                                        softLimit: round.timeLimit, streak: newStreak)
            let reasons = state.lives.registerCorrect(
                exact: exact,
                survivedInversion: round.isInversionRound,
                totalScore: state.score.score,
                today: state.currentDay)
            state.d = curve.advanced(state.d, correct: true,
                                     streak: state.lives.streak, elapsed: elapsed)
            state.maxDReached = max(state.maxDReached, state.d)
            state.level += 1

            emit(.correct(exact: exact, streak: state.lives.streak))
            emit(.leveledUp(level: state.level))
            for reason in reasons {
                emit(.lifeGained(reason: reason, total: state.lives.current))
            }
            emitMilestoneCrossings(from: prevD, to: state.d)
        } else {
            let gameOver = state.lives.registerIncorrect()
            state.d = curve.advanced(state.d, correct: false,
                                     streak: 0, elapsed: elapsed)
            emit(.incorrect(livesRemaining: state.lives.current))
            emit(.lifeLost(total: state.lives.current))
            if gameOver {
                emit(.gameOver(finalScore: state.score.score, level: state.level, maxD: state.maxDReached))
                current = nil
                return RoundResult(roundID: round.id, correct: false, exact: false,
                                   chosen: pair, elapsed: elapsed, scoreAwarded: 0)
            }
        }

        let result = RoundResult(roundID: round.id, correct: correct, exact: exact,
                                 chosen: pair, elapsed: elapsed, scoreAwarded: awarded)
        state.roundIndex += 1
        generateNextRound(flipAllowed: true)
        return result
    }

    /// The per-round timer ran out. Costs a life like a wrong answer, then
    /// advances (or ends the game).
    public func timeUp() {
        guard current != nil else { return }
        let gameOver = state.lives.registerIncorrect()
        state.d = curve.advanced(state.d, correct: false, streak: 0, elapsed: 0)
        emit(.timeout(livesRemaining: state.lives.current))
        emit(.lifeLost(total: state.lives.current))
        if gameOver {
            emit(.gameOver(finalScore: state.score.score, level: state.level, maxD: state.maxDReached))
            current = nil
            return
        }
        state.roundIndex += 1
        generateNextRound(flipAllowed: true)
    }

    public func snapshot() -> GameState { state }

    public func finish() { continuation.finish() }

    // MARK: - Internals

    private func generateNextRound(flipAllowed: Bool) {
        var didFlip = false
        if flipAllowed {
            didFlip = state.scheduler.shouldFlip(d: state.d, roundIndex: state.roundIndex,
                                                 rng: &state.rng)
            if didFlip {
                state.isInverted.toggle()
                state.scheduler.noteFlip(at: state.roundIndex)
            }
        }
        let mode = state.mode
        let round = generator.makeRound(index: state.roundIndex, d: state.d, mode: mode,
                                        isInversionRound: didFlip, rng: &state.rng)
        current = round
        if didFlip {
            emit(state.isInverted ? .inversionBegan(to: mode) : .inversionEnded(to: mode))
        }
        emit(.roundPresented(round))
    }

    private func emitMilestoneCrossings(from a: Double, to b: Double) {
        for m in Self.milestones where a < m && b >= m {
            emit(.difficultyMilestone(d: m))
        }
    }

    private func emit(_ event: FeedbackEvent) {
        lastEvent = event
        continuation.yield(event)
    }

    /// Days since the Unix epoch in the current calendar — stable per local day.
    public static func dayNumber(from date: Date = Date()) -> Int {
        let start = Calendar.current.startOfDay(for: date)
        return Int(start.timeIntervalSince1970 / 86_400)
    }
}
