import Foundation
import FormEngine
import Synchronization
@testable import CoachAI

struct FakeError: Error {}

/// Scripted model. Records the requests it gets.
final class FakeModel: CoachLanguageModel {
    struct Log {
        var reviews: [SetSummaryInput] = []
        var plans: [CoachPlanRequest] = []
        var chats: [CoachChatRequest] = []

        var isEmpty: Bool { reviews.isEmpty && plans.isEmpty && chats.isEmpty }
    }

    typealias ReviewScript = @Sendable () async throws -> SetReviewDraft
    typealias PlanScript = @Sendable () async throws -> WeeklyPlanDraft
    /// `request` counts chat requests from zero.
    typealias ChatScript = @Sendable (
        _ request: Int, _ question: String, _ onPartial: @Sendable (String) -> Void
    ) async throws -> String

    let status: CoachModelStatus
    private let review: ReviewScript
    private let plan: PlanScript
    private let chat: ChatScript
    private let state = Mutex(Log())

    init(
        status: CoachModelStatus = .ready,
        review: @escaping ReviewScript = { throw FakeError() },
        plan: @escaping PlanScript = { throw FakeError() },
        chat: @escaping ChatScript = { _, _, _ in throw FakeError() }
    ) {
        self.status = status
        self.review = review
        self.plan = plan
        self.chat = chat
    }

    var log: Log { state.withLock { $0 } }

    func generateReview(of set: SetSummaryInput) async throws -> SetReviewDraft {
        state.withLock { $0.reviews.append(set) }
        return try await review()
    }

    func generatePlan(for request: CoachPlanRequest) async throws -> WeeklyPlanDraft {
        state.withLock { $0.plans.append(request) }
        return try await plan()
    }

    func answer(
        to request: CoachChatRequest,
        onPartial: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        let index = state.withLock {
            $0.chats.append(request)
            return $0.chats.count - 1
        }
        return try await chat(index, request.question, onPartial)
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

/// Collects values from a `@Sendable` callback.
final class Recorder: Sendable {
    private let state = Mutex<[String]>([])
    var values: [String] { state.withLock { $0 } }
    func append(_ value: String) { state.withLock { $0.append(value) } }
}
