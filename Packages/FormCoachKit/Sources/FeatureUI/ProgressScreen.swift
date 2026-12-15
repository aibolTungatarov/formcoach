import SwiftUI
import Charts

/// Weekly progress: reps per week and average technique score.
public struct ProgressScreen: View {
    private let stats: [WeeklyStat]

    public init(stats: [WeeklyStat] = DemoData.weeklyStats()) {
        self.stats = stats
    }

    private var totalReps: Int { stats.reduce(0) { $0 + $1.reps } }
    private var lastScore: Int { Int((stats.last?.score ?? 0).rounded()) }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    HStack(spacing: 12) {
                        StatTile(title: "Повторений", value: "\(totalReps)", symbol: "repeat")
                        StatTile(title: "Техника сейчас", value: "\(lastScore)", symbol: "checkmark.seal")
                    }

                    ChartCard(title: "Повторения по неделям") {
                        Chart(stats) { stat in
                            BarMark(
                                x: .value("Неделя", stat.weekStart, unit: .weekOfYear),
                                y: .value("Повторения", stat.reps)
                            )
                            .foregroundStyle(Color.accentColor.gradient)
                            .cornerRadius(6)
                        }
                        .frame(height: 200)
                    }

                    ChartCard(title: "Оценка техники") {
                        Chart(stats) { stat in
                            LineMark(
                                x: .value("Неделя", stat.weekStart, unit: .weekOfYear),
                                y: .value("Оценка", stat.score)
                            )
                            .interpolationMethod(.catmullRom)
                            .foregroundStyle(Color.accentColor)
                            .symbol(.circle)
                        }
                        .chartYScale(domain: 0.0...100.0)
                        .frame(height: 200)
                    }
                }
                .padding()
            }
            .navigationTitle("Прогресс")
        }
    }
}

private struct StatTile: View {
    let title: String
    let value: String
    let symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: symbol)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title.bold().monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.background.secondary, in: .rect(cornerRadius: 16))
    }
}

private struct ChartCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
            content
        }
        .padding()
        .background(.background.secondary, in: .rect(cornerRadius: 20))
    }
}

#Preview {
    ProgressScreen()
}
