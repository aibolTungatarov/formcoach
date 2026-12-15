import Foundation

/// Whether the on-device model can be used for Russian text right now.
public enum CoachModelStatus: Sendable, Equatable {
    case ready
    /// No Apple Intelligence on this device, it is turned off, or the model is still downloading.
    case unavailable
    /// The model works, but does not list Russian among its languages.
    case unsupportedLanguage
}

/// Why the model gave no usable answer. Every case leads to the built-in fallback;
/// `contextOverflow` in the chat is first retried with a condensed session.
public enum CoachModelError: Error, Equatable {
    case unavailable
    case unsupportedLanguage
    /// Guardrail violation or refusal.
    case refused
    case contextOverflow
    case failed(String)
}

/// A review as the model produced it, possibly incomplete while streaming.
public struct SetReviewDraft: Sendable, Equatable {
    public var summary: String
    public var tips: [String]
    public var encouragement: String

    public init(summary: String = "", tips: [String] = [], encouragement: String = "") {
        self.summary = summary
        self.tips = tips
        self.encouragement = encouragement
    }
}

/// A plan as the model produced it, before validation.
public struct WeeklyPlanDraft: Sendable, Equatable {
    public struct Item: Sendable, Equatable {
        public var exercise: String
        public var sets: Int
        public var reps: Int

        public init(exercise: String, sets: Int, reps: Int) {
            self.exercise = exercise
            self.sets = sets
            self.reps = reps
        }
    }

    public struct Day: Sendable, Equatable {
        public var focus: String
        public var exercises: [Item]

        public init(focus: String, exercises: [Item]) {
            self.focus = focus
            self.exercises = exercises
        }
    }

    public var days: [Day]

    public init(days: [Day]) {
        self.days = days
    }
}

/// A finished question and answer, used to rebuild a condensed chat session.
public struct CoachChatTurn: Sendable, Equatable {
    public var question: String
    public var answer: String

    public init(question: String, answer: String) {
        self.question = question
        self.answer = answer
    }
}

/// Access to the language model, injectable so that the coach logic is testable without Apple Intelligence.
/// All methods run in the caller's task and must stop when it is cancelled.
public protocol CoachLanguageModel: Sendable {
    /// Checked before every request: availability changes at runtime.
    var status: CoachModelStatus { get }

    /// Generates a review. `onPartial` receives the growing draft; the complete one is returned.
    func generateReview(
        instructions: String,
        prompt: String,
        onPartial: @escaping @Sendable (SetReviewDraft) -> Void
    ) async throws -> SetReviewDraft

    func generatePlan(instructions: String, prompt: String) async throws -> WeeklyPlanDraft

    /// Starts a chat session that already knows `turns` and can read `history` through a tool.
    func makeChatSession(
        instructions: String,
        turns: [CoachChatTurn],
        history: any WorkoutHistoryProviding
    ) -> any CoachChatSession
}

/// One multi-turn chat. Callers must not send a question before the previous one has finished.
public protocol CoachChatSession: Sendable {
    /// `onPartial` receives the whole answer so far, not just the new characters.
    func answer(to question: String, onPartial: @escaping @Sendable (String) -> Void) async throws -> String
}

/// Stand-in for platforms without a language model.
public struct UnavailableCoachModel: CoachLanguageModel {
    public init() {}

    public var status: CoachModelStatus { .unavailable }

    public func generateReview(
        instructions: String,
        prompt: String,
        onPartial: @escaping @Sendable (SetReviewDraft) -> Void
    ) async throws -> SetReviewDraft {
        throw CoachModelError.unavailable
    }

    public func generatePlan(instructions: String, prompt: String) async throws -> WeeklyPlanDraft {
        throw CoachModelError.unavailable
    }

    public func makeChatSession(
        instructions: String,
        turns: [CoachChatTurn],
        history: any WorkoutHistoryProviding
    ) -> any CoachChatSession {
        Session()
    }

    private struct Session: CoachChatSession {
        func answer(to question: String, onPartial: @escaping @Sendable (String) -> Void) async throws -> String {
            throw CoachModelError.unavailable
        }
    }
}

/// The model this device offers. Check `status` before relying on it.
public enum CoachModelFactory {
    public static func make() -> any CoachLanguageModel {
        #if canImport(FoundationModels)
        return FoundationModelsCoachModel()
        #else
        return UnavailableCoachModel()
        #endif
    }
}

// MARK: - Shared helpers

/// Rethrows cancellation as `CancellationError`, however the failing call reported it.
/// Returns normally for any other error, which callers then turn into a fallback.
func rethrowIfCancelled(_ error: any Error) throws {
    if error is CancellationError || Task.isCancelled { throw CancellationError() }
}

/// Runs `body` in a task that is cancelled as soon as the consumer stops iterating.
func cancellableStream<Element: Sendable>(
    _ body: @escaping @Sendable (_ yield: @escaping @Sendable (Element) -> Void) async throws -> Void
) -> AsyncThrowingStream<Element, any Error> {
    AsyncThrowingStream { continuation in
        let task = Task {
            do {
                try await body { continuation.yield($0) }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        continuation.onTermination = { _ in task.cancel() }
    }
}
