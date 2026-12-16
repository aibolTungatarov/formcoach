import Foundation
import FormEngine

/// Whether the app can ask the language model at all. Says nothing about the network:
/// that only becomes known when a request fails.
public enum CoachModelStatus: Sendable, Equatable {
    case ready
    /// This build has no coach server address.
    case notConfigured
}

/// Why the model gave no usable answer. Every case leads to the built-in fallback.
public enum CoachModelError: String, Error, Sendable, Codable, CaseIterable {
    /// No internet connection.
    case offline
    case timedOut
    /// Too many requests, from this device or overall.
    case busy
    /// The model declined to answer.
    case refused
    /// The server does not accept this app's requests: wrong token, address or setup.
    case rejected
    /// The server or the model failed, or the connection broke.
    case unavailable

    /// For the user, next to the built-in text shown instead.
    public var message: String {
        switch self {
        case .offline: localized(ru: "Нет подключения к интернету.", en: "No internet connection.")
        case .timedOut: localized(ru: "ИИ-тренер не ответил вовремя.", en: "The AI coach didn't answer in time.")
        case .busy: localized(ru: "ИИ-тренер сейчас перегружен. Попробуй через минуту.", en: "The AI coach is busy right now. Try again in a minute.")
        case .refused: localized(ru: "ИИ-тренер не смог на это ответить.", en: "The AI coach couldn't answer that.")
        case .rejected: localized(ru: "Сервер ИИ-тренера не принял запрос приложения.", en: "The AI coach server didn't accept the app's request.")
        case .unavailable: localized(ru: "ИИ-тренер сейчас недоступен.", en: "The AI coach is unavailable right now.")
        }
    }

    /// Models other than the cloud one may fail in their own ways.
    init(anyError error: any Error) { self = (error as? CoachModelError) ?? .unavailable }
}

/// A review as the model produced it, before cleanup.
public struct SetReviewDraft: Sendable, Equatable, Decodable {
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
public struct WeeklyPlanDraft: Sendable, Equatable, Decodable {
    public struct Item: Sendable, Equatable, Decodable {
        public var exercise: String
        public var sets: Int
        public var reps: Int

        public init(exercise: String, sets: Int, reps: Int) {
            self.exercise = exercise
            self.sets = sets
            self.reps = reps
        }
    }

    public struct Day: Sendable, Equatable, Decodable {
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

/// A finished question and answer, sent along so the model remembers the conversation.
public struct CoachChatTurn: Sendable, Equatable {
    public var question: String
    public var answer: String

    public init(question: String, answer: String) {
        self.question = question
        self.answer = answer
    }
}

/// What a weekly plan is based on.
public struct CoachPlanRequest: Sendable, Equatable {
    public var profile: CoachProfile
    /// Workout summary as text.
    public var history: String

    public init(profile: CoachProfile, history: String) {
        self.profile = profile
        self.history = history
    }
}

public struct CoachChatRequest: Sendable, Equatable {
    public var question: String
    /// Earlier questions and answers, oldest first.
    public var turns: [CoachChatTurn]
    public var profile: CoachProfile
    /// Workout summary as text.
    public var history: String

    public init(question: String, turns: [CoachChatTurn], profile: CoachProfile, history: String) {
        self.question = question
        self.turns = turns
        self.profile = profile
        self.history = history
    }
}

/// Access to the language model, injectable so that the coach logic is testable without a server.
/// All methods run in the caller's task and must stop when it is cancelled.
public protocol CoachLanguageModel: Sendable {
    var status: CoachModelStatus { get }

    func generateReview(of set: SetSummaryInput) async throws -> SetReviewDraft

    func generatePlan(for request: CoachPlanRequest) async throws -> WeeklyPlanDraft

    /// `onPartial` receives the whole answer so far, not just the new characters.
    func answer(
        to request: CoachChatRequest,
        onPartial: @escaping @Sendable (String) -> Void
    ) async throws -> String
}

/// Stand-in for builds without a coach server.
public struct UnavailableCoachModel: CoachLanguageModel {
    public init() {}

    public var status: CoachModelStatus { .notConfigured }

    public func generateReview(of set: SetSummaryInput) async throws -> SetReviewDraft {
        throw CoachModelError.unavailable
    }

    public func generatePlan(for request: CoachPlanRequest) async throws -> WeeklyPlanDraft {
        throw CoachModelError.unavailable
    }

    public func answer(
        to request: CoachChatRequest,
        onPartial: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        throw CoachModelError.unavailable
    }
}

public enum CoachModelFactory {
    /// The cloud model if the app's Info.plist says where its server is.
    public static func make(bundle: Bundle = .main) -> any CoachLanguageModel {
        guard let configuration = CloudCoachConfiguration(bundle: bundle) else { return UnavailableCoachModel() }
        return CloudCoachModel(configuration: configuration)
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
