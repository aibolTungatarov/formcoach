import Foundation
import FormEngine

/// The coach server (`server/` in this repository), which asks the language model.
/// The server owns the prompts; the app sends only facts: never video, frames or poses.
public struct CloudCoachModel: CoachLanguageModel {
    static let tokenHeader = "X-App-Token"

    private let configuration: CloudCoachConfiguration
    private let session: URLSession
    private let retryDelay: Duration

    public init(configuration: CloudCoachConfiguration) {
        self.init(configuration: configuration, session: Self.sharedSession)
    }

    init(configuration: CloudCoachConfiguration, session: URLSession, retryDelay: Duration = .seconds(1)) {
        self.configuration = configuration
        self.session = session
        self.retryDelay = retryDelay
    }

    /// No cookies and nothing written to disk.
    private static let sharedSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }()

    public var status: CoachModelStatus { .ready }

    public func generateReview(of set: SetSummaryInput) async throws -> SetReviewDraft {
        try await fetch("v1/review", body: ReviewBody(set), timeout: 30)
    }

    public func generatePlan(for request: CoachPlanRequest) async throws -> WeeklyPlanDraft {
        try await fetch("v1/plan", body: PlanBody(request), timeout: 60)
    }

    public func answer(
        to request: CoachChatRequest,
        onPartial: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        let urlRequest = try makeRequest("v1/chat", body: ChatBody(request), timeout: 30)
        // Once the user has seen a part of the answer, starting over would make it jump.
        var hasStarted = false
        return try await retryingOnce(if: { !hasStarted }) {
            try await mappingErrors {
                let (bytes, response) = try await session.bytes(for: urlRequest)
                if let error = try await Self.failure(response, body: { try await bytes.collect(upTo: 4_096) }) {
                    throw error
                }
                var parser = ServerSentEventParser()
                var text = ""
                for try await byte in bytes {
                    guard let event = parser.consume(byte) else { continue }
                    switch event.name {
                    case "delta":
                        text += try JSONDecoder().decode(ChatDelta.self, from: Data(event.data.utf8)).text
                        hasStarted = true
                        onPartial(text)
                    case "done":
                        return text
                    case "error":
                        let code = try? JSONDecoder().decode(ErrorBody.Details.self, from: Data(event.data.utf8)).code
                        throw CoachModelError(code: code)
                    default:
                        break
                    }
                }
                // Without `done` the answer was cut off.
                throw CoachModelError.unavailable
            }
        }
    }

    // MARK: - Transport

    private func fetch<Response: Decodable>(
        _ path: String,
        body: some Encodable,
        timeout: TimeInterval
    ) async throws -> Response {
        let request = try makeRequest(path, body: body, timeout: timeout)
        return try await retryingOnce {
            try await mappingErrors {
                let (data, response) = try await session.data(for: request)
                if let error = try await Self.failure(response, body: { data }) { throw error }
                return try JSONDecoder().decode(Response.self, from: data)
            }
        }
    }

    /// `timeout` limits the wait for the next piece of data, not the whole response.
    private func makeRequest(_ path: String, body: some Encodable, timeout: TimeInterval) throws -> URLRequest {
        var request = URLRequest(url: configuration.baseURL.appending(path: path), timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(configuration.appToken, forHTTPHeaderField: Self.tokenHeader)
        request.httpBody = try JSONEncoder().encode(body)
        return request
    }

    /// The error in a response, or `nil` if it succeeded.
    private static func failure(
        _ response: URLResponse,
        body: () async throws -> Data
    ) async throws -> CoachModelError? {
        guard let response = response as? HTTPURLResponse else { return .unavailable }
        guard response.statusCode != 200 else { return nil }
        if let error = try? JSONDecoder().decode(ErrorBody.self, from: await body()) {
            return CoachModelError(code: error.error.code)
        }
        // Not from our server: a wrong address or something in between.
        return (400..<500).contains(response.statusCode) ? .rejected : .unavailable
    }

    /// Only for failures that may pass by themselves in a moment.
    private func retryingOnce<T>(
        if canRetry: () -> Bool = { true },
        _ body: () async throws -> T
    ) async throws -> T {
        do {
            return try await body()
        } catch CoachModelError.unavailable where canRetry() {
            try await Task.sleep(for: retryDelay)
            return try await body()
        }
    }
}

/// Runs a request and translates its errors. A response that merely ends early because of
/// cancellation is reported as cancellation too.
private func mappingErrors<T>(_ body: () async throws -> T) async throws -> T {
    do {
        let result = try await body()
        try Task.checkCancellation()
        return result
    } catch {
        try rethrowIfCancelled(error)
        throw (error as? CoachModelError) ?? CoachModelError(transportError: error)
    }
}

extension CoachModelError {
    /// From the server's error codes (`server/src/errors.ts`).
    init(code: String?) {
        self = switch code {
        case "refused": .refused
        case "rate_limited", "upstream_busy": .busy
        case "upstream_error", "bad_model_output", nil: .unavailable
        default: .rejected
        }
    }

    init(transportError error: any Error) {
        self = switch (error as? URLError)?.code {
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff: .offline
        case .timedOut: .timedOut
        default: .unavailable
        }
    }
}

extension AsyncSequence where Element == UInt8 {
    fileprivate func collect(upTo limit: Int) async throws -> Data {
        var data = Data()
        for try await byte in self {
            data.append(byte)
            if data.count == limit { break }
        }
        return data
    }
}

// MARK: - Bodies (the contract is in server/src/schemas.ts)

/// Every body says which language to answer in; a server that doesn't know the field ignores it.
private struct ReviewBody: Encodable {
    struct Issue: Encodable {
        var title: String
        var count: Int
    }

    var language = AppLanguage.current
    var exercise: String
    var reps: Int
    var score: Int
    var issues: [Issue]

    init(_ set: SetSummaryInput) {
        exercise = set.exercise.rawValue
        reps = set.reps.clamped(to: 1...1_000)
        score = set.score
        issues = TemplateCoachService.rankIssues(set.issues).prefix(20).map {
            Issue(title: $0.text.truncated(to: 100), count: $0.count)
        }
    }
}

private struct PlanBody: Encodable {
    struct Range: Encodable {
        var min: Int
        var max: Int

        init(_ range: ClosedRange<Int>) { (min, max) = (range.lowerBound, range.upperBound) }
    }

    struct Limits: Encodable {
        var days: Range
        var sets: Range
        var reps: Range
    }

    var language = AppLanguage.current
    var profile: CoachProfile
    var history: String
    var limits: Limits

    init(_ request: CoachPlanRequest) {
        profile = request.profile
        history = request.history
        let limits = PlanLimits(level: request.profile.level)
        self.limits = Limits(days: Range(limits.days), sets: Range(limits.sets), reps: Range(limits.reps))
    }
}

private struct ChatBody: Encodable {
    struct Message: Encodable {
        var role: String
        var content: String
    }

    var language = AppLanguage.current
    var profile: CoachProfile
    var history: String
    var messages: [Message]

    init(_ request: CoachChatRequest) {
        profile = request.profile
        history = request.history
        messages = request.turns.flatMap {
            [Message(role: "user", content: $0.question), Message(role: "assistant", content: $0.answer)]
        } + [Message(role: "user", content: request.question)]
    }
}

private struct ChatDelta: Decodable {
    var text: String
}

private struct ErrorBody: Decodable {
    struct Details: Decodable {
        var code: String
    }

    var error: Details
}
