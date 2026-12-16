import SwiftUI
import CoachAI
import FormEngine
import Persistence
import SwiftData

/// Results of a finished set: overall score, per-rep issues and the AI coach card.
public struct SetReportView: View {
    @Environment(\.modelContext) private var modelContext
    private let report: SetReport

    public init(report: SetReport) {
        self.report = report
    }

    public var body: some View {
        Group {
            if report.reps.isEmpty {
                emptyState
            } else {
                ScrollView {
                    VStack(spacing: 24) {
                        header
                        coachCard
                        HealthOfferCard(setID: report.id)
                        repsSection
                    }
                    .padding()
                }
            }
        }
        .navigationTitle("Итоги подхода")
        .inlineNavigationTitle()
    }

    private var emptyState: some View {
        ContentUnavailableView(
            "Повторений нет",
            systemImage: "figure.strengthtraining.traditional",
            description: Text("Подход не сохранён. Проверь, что всё тело видно в кадре, и выполняй движение на полную амплитуду.")
        )
    }

    private var header: some View {
        VStack(spacing: 12) {
            ScoreRing(score: report.score)
            Text(report.exercise.displayName)
                .font(.title2.bold())
            HStack(spacing: 16) {
                Label("\(report.reps.count) повт.", systemImage: "repeat")
                Label(
                    Duration.seconds(report.duration).formatted(.time(pattern: .minuteSecond)),
                    systemImage: "timer"
                )
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            Text(report.date, format: .dateTime.day().month(.wide).hour().minute())
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var coachCard: some View {
        if let saved = report.coachSummary {
            VStack(alignment: .leading, spacing: 12) {
                Label("Разбор подхода", systemImage: "text.bubble")
                    .font(.headline)
                    .foregroundStyle(.tint)
                    .accessibilityAddTraits(.isHeader)
                Text(saved)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(.background.secondary, in: .rect(cornerRadius: 20))
        } else {
            CoachReviewCard(input: SetSummaryInput(
                exercise: report.exercise,
                reps: report.reps.count,
                issues: report.reps.flatMap(\.issues),
                score: report.score
            )) { review in
                // A stand-in for a failed AI review isn't saved, so the AI gets another chance next time.
                guard review.fallbackReason == nil else { return }
                // The report stays useful if this fails; the review is made again next time.
                try? WorkoutRepository(context: modelContext).saveCoachSummary(review.storedText, forSet: report.id)
            }
        }
    }

    private var repsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Повторения")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            ForEach(report.reps) { rep in
                RepRow(rep: rep)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ScoreRing: View {
    let score: Int
    var lineWidth: CGFloat = 14
    @ScaledMetric(relativeTo: .largeTitle) private var scale: CGFloat = 1

    /// Grows with the text, but must still fit on the screen.
    private var ringScale: CGFloat { min(max(scale, 1), 1.6) }
    private var progress: Double { Double(min(max(score, 0), 100)) / 100 }

    var body: some View {
        ZStack {
            Circle()
                .stroke(.quaternary, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(scoreColor(score).gradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text("\(score)")
                    .font(.system(size: 48 * ringScale, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("из 100")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        }
        .frame(width: 160 * ringScale, height: 160 * ringScale)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Оценка техники \(score) из 100")
    }
}

/// The number keeps the text color, because colored digits are hard to read; the tile shows the rating.
struct ScoreBadge: View {
    let score: Int

    var body: some View {
        Text("\(score)")
            .font(.headline.monospacedDigit())
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(scoreColor(score).opacity(0.25), in: .capsule)
            .accessibilityLabel("Оценка \(score)")
    }
}

struct RepRow: View {
    let rep: RepResult
    @ScaledMetric(relativeTo: .headline) private var numberSize: CGFloat = 32

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(rep.number)")
                .font(.headline.monospacedDigit())
                .frame(minWidth: numberSize, minHeight: numberSize)
                .background(.quaternary, in: .circle)
                .accessibilityLabel("Повторение \(rep.number)")

            VStack(alignment: .leading, spacing: 4) {
                if rep.issues.isEmpty {
                    Label {
                        Text("Чисто")
                    } icon: {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    }
                } else {
                    ForEach(rep.issues, id: \.self) { issue in
                        Label {
                            Text(issue)
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        }
                    }
                }
            }
            .font(.subheadline)
            .frame(maxWidth: .infinity, alignment: .leading)

            ScoreBadge(score: rep.score)
        }
        .padding(12)
        .background(.background.secondary, in: .rect(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }
}

func scoreColor(_ score: Int) -> Color {
    switch score {
    case 85...: .green
    case 70..<85: .yellow
    default: .red
    }
}

#Preview {
    NavigationStack {
        SetReportView(report: DemoData.sampleReport())
    }
}

#Preview("No reps") {
    NavigationStack {
        SetReportView(report: DemoData.sampleReport(repCount: 0))
    }
}
