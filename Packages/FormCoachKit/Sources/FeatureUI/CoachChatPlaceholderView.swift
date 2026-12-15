import SwiftUI

/// Placeholder for the AI coach chat: mock conversation and a disabled input field.
public struct CoachChatPlaceholderView: View {
    private let messages: [ChatMessage]
    @State private var draft = ""

    public init(messages: [ChatMessage] = DemoData.chatMessages) {
        self.messages = messages
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(messages) { message in
                        MessageBubble(message: message)
                    }
                }
                .padding()
            }
            .defaultScrollAnchor(.bottom)
            .safeAreaInset(edge: .bottom) {
                inputBar
            }
            .navigationTitle("Тренер")
        }
    }

    private var inputBar: some View {
        HStack(spacing: 12) {
            TextField("Чат с тренером скоро появится", text: $draft)
                .textFieldStyle(.plain)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .glassEffect()
            Button {
            } label: {
                Image(systemName: "arrow.up")
                    .font(.headline)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.circle)
            .accessibilityLabel("Отправить")
        }
        .disabled(true)
        .padding(.horizontal)
        .padding(.bottom, 8)
    }
}

private struct MessageBubble: View {
    let message: ChatMessage

    var body: some View {
        HStack {
            if message.isFromUser { Spacer(minLength: 48) }
            Text(message.text)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .foregroundStyle(message.isFromUser ? Color.white : Color.primary)
                .background(
                    message.isFromUser ? Color.accentColor : Color.secondary.opacity(0.15),
                    in: .rect(cornerRadius: 18)
                )
            if !message.isFromUser { Spacer(minLength: 48) }
        }
    }
}

#Preview {
    CoachChatPlaceholderView()
}
