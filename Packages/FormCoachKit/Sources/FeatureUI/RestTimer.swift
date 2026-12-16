import SwiftUI

/// The rest between two sets. Based on dates, so it stays right while the app is in the background.
struct RestTimer: Equatable {
    private(set) var startedAt: Date
    private(set) var endsAt: Date

    init(startedAt: Date, duration: TimeInterval) {
        self.startedAt = startedAt
        endsAt = startedAt.addingTimeInterval(duration)
    }

    /// Whole seconds left, rounded up: shows 0 only when the rest is over.
    func secondsLeft(at date: Date) -> Int {
        max(0, Int(endsAt.timeIntervalSince(date).rounded(.up)))
    }

    func isOver(at date: Date) -> Bool { date >= endsAt }

    /// How much of the rest has passed, 0...1.
    func progress(at date: Date) -> Double {
        let duration = endsAt.timeIntervalSince(startedAt)
        guard duration > 0 else { return 1 }
        return min(max(date.timeIntervalSince(startedAt) / duration, 0), 1)
    }

    /// Adds time; a rest that is already over starts again from `date`.
    mutating func extend(by seconds: TimeInterval, at date: Date) {
        if isOver(at: date) { self = RestTimer(startedAt: date, duration: 0) }
        endsAt += seconds
    }
}

/// Bar under the set report: the time left to rest and the way to the next set.
struct RestBar: View {
    @Binding var timer: RestTimer
    let nextSet: Int
    let onOver: () -> Void
    let onNext: () -> Void

    var body: some View {
        TimelineView(.periodic(from: timer.startedAt, by: 1)) { context in
            let isOver = timer.isOver(at: context.date)
            VStack(spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(isOver ? "Отдых окончен" : "Отдых")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text(isOver ? String(localized: "Пора на подход \(nextSet)") : Self.format(timer.secondsLeft(at: context.date)))
                            .font(.title2.bold().monospacedDigit())
                    }
                    .accessibilityElement(children: .combine)
                    Spacer()
                    Button("+30 с") { timer.extend(by: 30, at: .now) }
                        .buttonStyle(.glass)
                        .accessibilityLabel("Добавить 30 секунд отдыха")
                }
                ProgressView(value: timer.progress(at: context.date))
                    .tint(isOver ? .green : .accentColor)
                    .accessibilityHidden(true)
                Button(action: onNext) {
                    Label("Начать подход \(nextSet)", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
            }
        }
        // The bar lies over the report; larger text would leave no room to read it.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding()
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
        .padding(.horizontal)
        .padding(.bottom, 8)
        .task(id: timer.endsAt) {
            let left = timer.endsAt.timeIntervalSinceNow
            // Coming back to a rest that has already ended must not announce it again.
            guard left > 0 else { return }
            do { try await Task.sleep(for: .seconds(left)) } catch { return }
            onOver()
        }
    }

    private static func format(_ seconds: Int) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond(padMinuteToLength: 1)))
    }
}

#Preview {
    @Previewable @State var timer = RestTimer(startedAt: .now, duration: 60)
    RestBar(timer: $timer, nextSet: 2, onOver: {}, onNext: {})
}
