import Foundation
import FormEngine
import Synchronization
@testable import CoachAI

struct FakeError: Error {}

/// Scripted model. Records prompts and how many sessions and simultaneous requests there were.
final class FakeModel: CoachLanguageModel {
    struct Log {
        var prompts: [String] = []
        var instructions: [String] = []
        var sessionTurns: [[CoachChatTurn]] = []
        var activePerSession: [Int: Int] = [:]
        var maxActivePerSession = 0
    }

    typealias ReviewScript = @Sendable (_ onPartial: @Sendable (SetReviewDraft) -> Void) async throws -> SetReviewDraft
    typealias PlanScript = @Sendable () async throws -> WeeklyPlanDraft
    /// `request` counts chat requests across all sessions, from zero.
    typealias ChatScript = @Sendable (
        _ request: Int, _ question: String, _ onPartial: @Sendable (String) -> Void
    ) async throws -> String

    let status: CoachModelStatus
    private let review: ReviewScript
    private let plan: PlanScript
    private let chat: ChatScript
    private let state = Mutex(Log())
    private let chatRequests = Mutex(0)

    init(
        status: CoachModelStatus = .ready,
        review: @escaping ReviewScript = { _ in throw FakeError() },
        plan: @escaping PlanScript = { throw FakeError() },
        chat: @escaping ChatScript = { _, _, _ in throw FakeError() }
    ) {
        self.status = status
        self.review = review
        self.plan = plan
        self.chat = chat
    }

    var log: Log { state.withLock { $0 } }

    private func record(instructions: String, prompt: String) {
        state.withLock {
            $0.instructions.append(instructions)
            $0.prompts.append(prompt)
        }
    }

    func generateReview(
        instructions: String,
        prompt: String,
        onPartial: @escaping @Sendable (SetReviewDraft) -> Void
    ) async throws -> SetReviewDraft {
        record(instructions: instructions, prompt: prompt)
        return try await review(onPartial)
    }

    func generatePlan(instructions: String, prompt: String) async throws -> WeeklyPlanDraft {
        record(instructions: instructions, prompt: prompt)
        return try await plan()
    }

    func makeChatSession(
        instructions: String,
        turns: [CoachChatTurn],
        history: any WorkoutHistoryProviding
    ) -> any CoachChatSession {
        let id = state.withLock {
            $0.sessionTurns.append(turns)
            return $0.sessionTurns.count
        }
        return Session(id: id, instructions: instructions, model: self)
    }

    private struct Session: CoachChatSession {
        let id: Int
        let instructions: String
        let model: FakeModel

        func answer(to question: String, onPartial: @escaping @Sendable (String) -> Void) async throws -> String {
            model.record(instructions: instructions, prompt: question)
            model.state.withLock {
                $0.activePerSession[id, default: 0] += 1
                $0.maxActivePerSession = max($0.maxActivePerSession, $0.activePerSession[id, default: 0])
            }
            defer { model.state.withLock { $0.activePerSession[id, default: 0] -= 1 } }
            let request = model.chatRequests.withLock { count in
                defer { count += 1 }
                return count
            }
            return try await model.chat(request, question, onPartial)
        }
    }
}

/// Returns everything it has, ignoring `limit` on purpose, and records the limits asked for.
final class FakeHistory: WorkoutHistoryProviding {
    private let entries: [WorkoutHistoryEntry]
    private let failure: (any Error)?
    private let limits = Mutex<[Int]>([])

    init(_ entries: [WorkoutHistoryEntry] = [], failure: (any Error)? = nil) {
        self.entries = entries
        self.failure = failure
    }

    var requestedLimits: [Int] { limits.withLock { $0 } }

    func recentSets(limit: Int) async throws -> [WorkoutHistoryEntry] {
        limits.withLock { $0.append(limit) }
        if let failure { throw failure }
        return entries
    }
}

extension WorkoutHistoryEntry {
    /// A set made `day` days after 1 December 2025, noon UTC.
    static func make(
        day: Int = 0,
        _ exercise: Exercise = .squat,
        reps: Int = 10,
        score: Int = 80,
        issues: [String] = []
    ) -> WorkoutHistoryEntry {
        WorkoutHistoryEntry(
            id: UUID(),
            date: Date(timeIntervalSince1970: 1_764_590_400 + Double(day) * 86_400),
            exercise: exercise,
            reps: reps,
            score: score,
            issues: issues,
            duration: 30
        )
    }
}

/// Blocks until the surrounding task is cancelled, then throws like a cancelled system call would.
func waitForCancellation() async throws {
    try await Task.sleep(for: .seconds(60))
}

/// Opens once; lets a test wait until the code under test has reached some point.
struct Gate: Sendable {
    private let stream: AsyncStream<Void>
    private let continuation: AsyncStream<Void>.Continuation

    init() { (stream, continuation) = AsyncStream.makeStream() }

    func open() { continuation.finish() }
    func wait() async { for await _ in stream {} }
}
