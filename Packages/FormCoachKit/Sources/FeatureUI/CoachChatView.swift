import CoachAI
import FormEngine
import SwiftUI

/// Chat with the coach and the entry point to the weekly plan.
public struct CoachChatView: View {
    @Environment(\.workoutHistory) private var history
    @AppStorage(AppStorageKeys.trainingGoal) private var goal: TrainingGoal = .technique
    @AppStorage(AppStorageKeys.trainingLevel) private var level: TrainingLevel = .beginner

    @State private var chat: CoachChatModel
    @State private var draft = ""
    @State private var isPlanShown = false
    @State private var position = ScrollPosition(edge: .top)
    /// Streaming text scrolls into view only while the user is at the bottom.
    @State private var followsBottom = true
    @FocusState private var isInputFocused: Bool

    private let model: any CoachLanguageModel

    public init(model: any CoachLanguageModel = CoachModelFactory.make()) {
        self.model = model
        _chat = State(initialValue: CoachChatModel(model: model))
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if chat.messages.isEmpty {
                        emptyState
                    } else {
                        ForEach(chat.messages) { message in
                            CoachMessageRow(
                                message: message,
                                isLast: message.id == chat.messages.last?.id,
                                onSuggestion: send,
                                onPlan: { isPlanShown = true }
                            )
                        }
                    }
                }
                .padding()
            }
            .scrollPosition($position)
            .scrollDismissesKeyboard(.interactively)
            .onScrollPhaseChange { _, phase, context in
                // Only the user's own scrolling changes this; growing content must not.
                guard phase == .idle || phase == .interacting || phase == .decelerating else { return }
                let geometry = context.geometry
                followsBottom = geometry.visibleRect.maxY >= geometry.contentSize.height - 60
            }
            .onChange(of: chat.messages) {
                if followsBottom { position.scrollTo(edge: .bottom) }
            }
            .safeAreaInset(edge: .bottom) { inputBar }
            .navigationTitle("Тренер")
            .toolbar {
                Button("План на неделю", systemImage: "calendar") { isPlanShown = true }
            }
            .sheet(isPresented: $isPlanShown) {
                WeeklyPlanView(profile: profile, model: model)
            }
        }
        .onDisappear { chat.cancel() }
    }

    private var profile: CoachProfile {
        CoachProfile(goalRawValue: goal.rawValue, levelRawValue: level.rawValue)
    }

    private func send(_ text: String) {
        guard !chat.isAnswering else { return }
        followsBottom = true
        chat.send(text, profile: profile, history: history)
    }

    // MARK: - Empty state

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text("О чём поговорим?")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Text("Спроси про технику, нагрузку или свой прогресс.")
                    .foregroundStyle(.secondary)
            }

            Button { isPlanShown = true } label: {
                HStack(spacing: 14) {
                    Image(systemName: "calendar")
                        .font(.title2)
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("План на неделю")
                            .font(.headline)
                        Text("Под твою цель, уровень и историю")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .padding()
                .background(.background.secondary, in: .rect(cornerRadius: 20))
                .contentShape(.rect(cornerRadius: 20))
            }
            .buttonStyle(.plain)

            SuggestionList(questions: CoachAnswer.starterQuestions, onSelect: send)

            Text(statusText)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var statusText: String {
        let source = switch chat.modelStatus {
        case .ready:
            String(localized: "Отвечает ИИ на сервере — он может ошибаться. Ему отправляются твои вопросы, цель, уровень и сводка тренировок, но не видео.")
        case .notConfigured:
            String(localized: "ИИ-тренер не подключён в этой сборке, поэтому ответы — из встроенных подсказок.")
        }
        return source + String(localized: " Тренер не заменяет врача.")
    }

    // MARK: - Input

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 12) {
            TextField("Спроси тренера", text: $draft, axis: .vertical)
                .lineLimit(1...5)
                .textFieldStyle(.plain)
                .focused($isInputFocused)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .glassEffect(in: .rect(cornerRadius: 22))

            Button(action: sendOrStop) {
                Image(systemName: chat.isAnswering ? "stop.fill" : "arrow.up")
                    .font(.headline)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.circle)
            .disabled(!chat.isAnswering && isDraftEmpty)
            .accessibilityLabel(chat.isAnswering ? "Остановить ответ" : "Отправить")
        }
        .padding(.horizontal)
        .padding(.bottom, 8)
    }

    private var isDraftEmpty: Bool {
        draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func sendOrStop() {
        if chat.isAnswering {
            chat.cancel()
        } else {
            send(draft)
            draft = ""
        }
    }
}

// MARK: - Messages

private struct CoachMessageRow: View {
    let message: CoachChatMessage
    let isLast: Bool
    let onSuggestion: (String) -> Void
    let onPlan: () -> Void

    var body: some View {
        if message.isFromUser {
            HStack {
                Spacer(minLength: 48)
                Text(message.text)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color.accentColor, in: .rect(cornerRadius: 18))
                    .accessibilityLabel("Ты: \(message.text)")
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                bubble
                footer
                if message.offersPlan, message.state == .complete {
                    Button("План на неделю", systemImage: "calendar", action: onPlan)
                        .buttonStyle(.bordered)
                }
                // Old suggestions would only clutter the conversation.
                if isLast, !message.suggestions.isEmpty {
                    SuggestionList(questions: message.suggestions, onSelect: onSuggestion)
                        .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, 32)
        }
    }

    @ViewBuilder
    private var bubble: some View {
        if message.text.isEmpty {
            if message.state == .streaming {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Тренер думает…")
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        } else {
            Text(message.text)
                .textSelection(.enabled)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color.secondary.opacity(0.15), in: .rect(cornerRadius: 18))
                .accessibilityLabel("Тренер: \(message.text)")
        }
    }

    @ViewBuilder
    private var footer: some View {
        if message.state != .streaming {
            VStack(alignment: .leading, spacing: 4) {
                if message.state == .stopped {
                    Text("Ответ остановлен")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let source = message.source {
                    CoachSourceLabel(source: source, fallbackReason: message.fallbackReason)
                }
            }
        }
    }
}

private struct SuggestionList: View {
    let questions: [String]
    let onSelect: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(questions, id: \.self) { question in
                Button { onSelect(question) } label: {
                    Text(question)
                        .multilineTextAlignment(.leading)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.roundedRectangle(radius: 14))
                .accessibilityHint("Задать этот вопрос тренеру")
            }
        }
    }
}

#Preview {
    CoachChatView()
}
