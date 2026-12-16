import CoachAI
import Foundation
import Observation

/// A message shown in the coach chat.
struct CoachChatMessage: Identifiable, Equatable {
    enum State: Equatable {
        case complete, streaming, stopped
    }

    let id = UUID()
    let isFromUser: Bool
    var text: String
    var state: State = .complete
    /// `nil` for the user's own messages and until the coach has said something.
    var source: SetReview.Source?
    /// Why the AI's answer is missing, if it was asked.
    var fallbackReason: CoachModelError?
    var suggestions: [String] = []
    var offersPlan = false
}

/// Chat state. One question at a time: `send` is ignored while an answer is in progress.
@MainActor
@Observable
final class CoachChatModel {
    private(set) var messages: [CoachChatMessage] = []

    private let model: any CoachLanguageModel
    private var conversation: CoachConversation?
    private var request: Task<Void, Never>?

    init(model: any CoachLanguageModel) {
        self.model = model
    }

    var isAnswering: Bool { request != nil }
    var modelStatus: CoachModelStatus { model.status }

    func send(_ text: String, profile: CoachProfile, history: any WorkoutHistoryProviding) {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isAnswering else { return }

        let conversation = conversation ?? CoachConversation(model: model, history: history)
        self.conversation = conversation

        messages.append(CoachChatMessage(isFromUser: true, text: question))
        let reply = CoachChatMessage(isFromUser: false, text: "", state: .streaming)
        messages.append(reply)

        request = Task { [weak self] in
            do {
                for try await answer in conversation.streamAnswer(to: question, profile: profile) {
                    self?.show(answer, in: reply.id)
                }
            } catch {
                // Only cancellation gets here: every other failure ends in a built-in answer.
            }
            // After `cancel()` another request may already be running, so leave its state alone.
            guard !Task.isCancelled else { return }
            self?.finish(reply.id)
        }
    }

    /// Stops the current answer and keeps the text received so far.
    func cancel() {
        guard let request else { return }
        request.cancel()
        if let last = messages.last { finish(last.id) }
    }

    private func show(_ answer: CoachAnswer, in id: UUID) {
        guard !Task.isCancelled else { return }
        update(id) {
            $0.text = answer.text
            $0.source = answer.source
            $0.fallbackReason = answer.fallbackReason
            $0.suggestions = answer.suggestions
            $0.offersPlan = answer.offersPlan
            $0.state = answer.isFinal ? .complete : .streaming
        }
    }

    private func finish(_ id: UUID) {
        request = nil
        update(id) {
            if $0.state == .streaming { $0.state = .stopped }
        }
    }

    private func update(_ id: UUID, _ change: (inout CoachChatMessage) -> Void) {
        guard let index = messages.lastIndex(where: { $0.id == id }) else { return }
        change(&messages[index])
    }
}
