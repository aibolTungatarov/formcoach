import Foundation
import FormEngine
import Testing
@testable import CoachAI

private typealias Server = StubURLProtocol.Server
private typealias Reply = StubURLProtocol.Reply

private let input = SetSummaryInput(
    exercise: .pushUp, reps: 8, issues: ["Таз провисает", "Недостаточная глубина", "Таз провисает"], score: 76
)
private let reviewJSON = #"{"summary":"Хорошо.","tips":["Держи корпус."],"encouragement":"Вперёд!"}"#
private let planJSON = #"""
    {"days":[{"focus":"Глубина","exercises":[{"exercise":"squat","sets":3,"reps":8}]},
    {"focus":"Корпус","exercises":[{"exercise":"pushUp","sets":2,"reps":10}]}]}
    """#
private let chat = CoachChatRequest(
    question: "А выпады?",
    turns: [CoachChatTurn(question: "Как приседать?", answer: "Ровно.")],
    profile: CoachProfile(goal: .strength, level: .advanced),
    history: "Приседания: 2 подхода"
)

private func delta(_ text: String) -> String { "event: delta\ndata: {\"text\":\"\(text)\"}\n\n" }
private let done = "event: done\ndata: {}\n\n"

private func sse(_ parts: String...) -> Reply { Reply(chunks: parts.map { Data($0.utf8) }) }

@Suite struct CloudCoachModelTests {
    // MARK: - Requests

    @Test func reviewRequest() async throws {
        let server = Server([.json(reviewJSON)])
        let draft = try await server.model.generateReview(of: input)
        #expect(draft == SetReviewDraft(summary: "Хорошо.", tips: ["Держи корпус."], encouragement: "Вперёд!"))

        let request = try #require(server.requests.first)
        #expect(request.url == "https://coach.test/v1/review")
        #expect(request.method == "POST")
        #expect(request.token == "test-token")
        #expect(try request.json() == [
            "language": "ru", "exercise": "pushUp", "reps": 8, "score": 76,
            "issues": [["title": "Таз провисает", "count": 2], ["title": "Недостаточная глубина", "count": 1]],
        ] as NSDictionary)
    }

    @Test func planRequest() async throws {
        let server = Server([.json(planJSON)])
        let draft = try await server.model.generatePlan(for: CoachPlanRequest(
            profile: CoachProfile(goal: .fitness, level: .beginner), history: "Подходов нет"
        ))
        #expect(draft.days.map(\.focus) == ["Глубина", "Корпус"])
        #expect(draft.days.first?.exercises == [.init(exercise: "squat", sets: 3, reps: 8)])

        let request = try #require(server.requests.first)
        #expect(request.url == "https://coach.test/v1/plan")
        #expect(try request.json() == [
            "language": "ru",
            "profile": ["goal": "fitness", "level": "beginner"],
            "history": "Подходов нет",
            "limits": ["days": ["min": 2, "max": 3], "sets": ["min": 1, "max": 3], "reps": ["min": 5, "max": 12]],
        ] as NSDictionary)
    }

    @Test func chatRequest() async throws {
        let server = Server([sse(delta("Да"), done)])
        _ = try await server.model.answer(to: chat) { _ in }
        let request = try #require(server.requests.first)
        #expect(request.url == "https://coach.test/v1/chat")
        #expect(request.token == "test-token")
        #expect(try request.json() == [
            "language": "ru",
            "profile": ["goal": "strength", "level": "advanced"],
            "history": "Приседания: 2 подхода",
            "messages": [
                ["role": "user", "content": "Как приседать?"],
                ["role": "assistant", "content": "Ровно."],
                ["role": "user", "content": "А выпады?"],
            ],
        ] as NSDictionary)
    }

    // MARK: - Chat stream

    @Test func chatStreamsGrowingText() async throws {
        // Chunk borders inside an event and inside a character must not matter.
        let bytes = Data((": comment\n\n" + delta("Ставь ") + delta("стопы\\nшире.") + done).utf8)
        let server = Server([Reply(chunks: bytes.map { Data([$0]) })])
        let partials = Recorder()
        let text = try await server.model.answer(to: chat) { partials.append($0) }
        #expect(text == "Ставь стопы\nшире.")
        #expect(partials.values == ["Ставь ", "Ставь стопы\nшире."])
    }

    @Test(arguments: [("refused", CoachModelError.refused), ("upstream_busy", .busy), ("misconfigured", .rejected)])
    func chatErrorEvent(code: String, expected: CoachModelError) async {
        let server = Server([sse(delta("Нач"), "event: error\ndata: {\"code\":\"\(code)\"}\n\n")])
        await #expect(throws: expected) { try await server.model.answer(to: chat) { _ in } }
        #expect(server.requests.count == 1)
    }

    @Test func cutOffAnswerIsNotRestarted() async {
        let server = Server([sse(delta("Нач")), sse(delta("Другой"), done)])
        await #expect(throws: CoachModelError.unavailable) { try await server.model.answer(to: chat) { _ in } }
        #expect(server.requests.count == 1)
    }

    @Test func chatIsRetriedBeforeItStarts() async throws {
        let server = Server([.error("upstream_error", status: 502), sse(delta("Да"), done)])
        #expect(try await server.model.answer(to: chat) { _ in } == "Да")
        #expect(server.requests.count == 2)
    }

    @Test(.timeLimit(.minutes(1))) func cancellingTheChatClosesTheConnection() async {
        let server = Server([Reply(chunks: [Data(delta("Нач").utf8)], hangs: true)])
        let model = server.model, started = Gate()
        let task = Task { try await model.answer(to: chat) { _ in started.open() } }
        await started.wait()
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        await server.stopped.wait()
    }

    // MARK: - Errors

    @Test(arguments: [
        (Reply.error("unauthorized", status: 401), CoachModelError.rejected),
        (.error("invalid_request", status: 400), .rejected),
        (.error("misconfigured", status: 500), .rejected),
        (.error("refused", status: 422), .refused),
        (.error("rate_limited", status: 429), .busy),
        (.error("upstream_busy", status: 503), .busy),
        (.json("<html>", status: 404), .rejected),
        (.failing(.notConnectedToInternet), .offline),
        (.failing(.timedOut), .timedOut),
    ])
    func lastingErrorsAreNotRetried(reply: StubURLProtocol.Reply, expected: CoachModelError) async {
        let server = Server([reply, .json(reviewJSON)])
        await #expect(throws: expected) { try await server.model.generateReview(of: input) }
        #expect(server.requests.count == 1)
    }

    @Test(arguments: [
        Reply.error("upstream_error", status: 502), .json("<html>", status: 500), .json("{}"),
        .failing(.networkConnectionLost), .failing(.cannotConnectToHost),
    ])
    func passingErrorsAreRetriedOnce(reply: StubURLProtocol.Reply) async throws {
        let recovering = Server([reply, .json(reviewJSON)])
        #expect(try await recovering.model.generateReview(of: input).summary == "Хорошо.")

        let broken = Server([reply, reply, .json(reviewJSON)])
        await #expect(throws: CoachModelError.unavailable) { try await broken.model.generateReview(of: input) }
        #expect(broken.requests.count == 2)
    }

    // MARK: - Whole path

    @Test func networkErrorEndsInBuiltInTexts() async throws {
        let model = Server(Array(repeating: .failing(.notConnectedToInternet), count: 3)).model
        let review = try await CloudCoachService(model: model).review(set: input)
        #expect(review.summary == TemplateCoachService().makeReview(input).summary)
        let plan = try await CoachPlanService(model: model).makePlan(for: CoachProfile(), history: EmptyWorkoutHistory())
        #expect(plan.days == TemplatePlanGenerator().makePlan(for: CoachProfile()).days)
        let answer = try await CoachConversation(model: model, history: EmptyWorkoutHistory())
            .answer(to: "Как делать выпады?", profile: CoachProfile())
        let builtIn = try await TemplateChatResponder()
            .answer(to: "Как делать выпады?", profile: CoachProfile(), history: EmptyWorkoutHistory())
        #expect(answer.text == builtIn.text)
        #expect([review.source, plan.source, answer.source] == [.template, .template, .template])
        #expect([review.fallbackReason, plan.fallbackReason, answer.fallbackReason] == [.offline, .offline, .offline])
    }

    // MARK: - Configuration

    @Test func configurationNeedsASafeAddressAndAToken() {
        typealias Configuration = CloudCoachConfiguration
        #expect(Configuration(baseURL: " https://coach.test ", appToken: " t ")?.appToken == "t")
        #expect(Configuration(baseURL: "http://localhost:8787", appToken: "t") != nil)
        for url in [nil, "", "https://", "http://coach.test", "$(COACH_BASE_URL)", "coach.test"] {
            #expect(Configuration(baseURL: url, appToken: "t") == nil)
        }
        #expect(Configuration(baseURL: "https://coach.test", appToken: " ") == nil)
        #expect(CoachModelFactory.make(bundle: Bundle(for: StubURLProtocol.self)).status == .notConfigured)
    }
}

@Suite struct ServerSentEventParserTests {
    private func parse(_ text: String) -> [ServerSentEvent] {
        var parser = ServerSentEventParser()
        return text.utf8.compactMap { parser.consume($0) }
    }

    @Test func followsTheFormat() {
        #expect(parse("event: a\r\ndata: 1\r\n\r\n") == [ServerSentEvent(name: "a", data: "1")])
        #expect(parse("data:x\ndata: y: z\n\n") == [ServerSentEvent(name: "message", data: "x\ny: z")])
        // No data, no event; and the name does not leak into the next one.
        #expect(parse("event: a\n\ndata: 1\n\n") == [ServerSentEvent(name: "message", data: "1")])
        #expect(parse(": ping\nid: 7\ndata: 1") == [])
    }
}
