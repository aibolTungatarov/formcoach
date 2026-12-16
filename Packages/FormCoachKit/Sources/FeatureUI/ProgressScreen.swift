import SwiftUI
import SwiftData
import Charts
import FormEngine
import Persistence

/// Training history: weekly charts, frequent issues and recent sets.
/// `@Query` refreshes the screen when a set is saved or deleted.
public struct ProgressScreen: View {
    static let historyLimit = 20

    @Query private var chartSets: [ExerciseSet]
    @Query private var recentSets: [ExerciseSet]
    @Environment(\.calendar) private var calendar
    @Environment(\.isStoreTemporary) private var isStoreTemporary
    @Environment(\.scenePhase) private var scenePhase
    @State private var now = Date.now
    @State private var showsSettings = false

    public init() {
        let since = ProgressSummary.firstWeekStart(endingAt: .now, calendar: .current)
        _chartSets = Query(WorkoutRepository.setsDescriptor(since: since))
        _recentSets = Query(WorkoutRepository.recentSetsDescriptor(limit: Self.historyLimit))
    }

    public var body: some View {
        NavigationStack {
            ProgressContent(
                summary: ProgressSummary(
                    sets: chartSets.map(WorkoutSetSnapshot.init), now: now, calendar: calendar
                ),
                history: recentSets.map(WorkoutSetSnapshot.init),
                isStoreTemporary: isStoreTemporary
            )
            .navigationTitle("Прогресс")
            .toolbar {
                Button("Настройки", systemImage: "gearshape") { showsSettings = true }
            }
            .navigationDestination(for: SetReport.self) { report in
                SetReportView(report: report)
            }
            .sheet(isPresented: $showsSettings) { SettingsView() }
        }
        // The current week changes while the app stays in memory.
        .onAppear { now = .now }
        .onChange(of: scenePhase) { now = .now }
    }
}

/// The screen without its data source, so previews can pass mock values.
struct ProgressContent: View {
    let summary: ProgressSummary
    let history: [WorkoutSetSnapshot]
    var isStoreTemporary = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if history.isEmpty {
            ContentUnavailableView {
                Label("Пока нет тренировок", systemImage: "chart.bar.xaxis")
            } description: {
                Text("Заверши первый подход на вкладке «Тренировка» — здесь появятся графики и история.")
                if isStoreTemporary { temporaryStoreNotice }
            }
        } else {
            ScrollView {
                VStack(spacing: 16) {
                    if isStoreTemporary { temporaryStoreNotice }
                    let tiles = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
                    tiles {
                        StatTile(title: "Повторений за 8 недель", value: "\(summary.totalReps)", symbol: "repeat")
                        StatTile(
                            title: "Средняя оценка недели",
                            value: summary.latestScore.map(String.init) ?? "—",
                            symbol: "checkmark.seal"
                        )
                    }
                    if summary.totalReps > 0 {
                        ChartCard(title: "Повторения по неделям") { repsChart }
                        ChartCard(title: "Оценка техники") { scoreChart }
                        ChartCard(title: "Частые ошибки") { issuesChart }
                    }
                    historySection
                }
                .padding()
            }
        }
    }

    private var temporaryStoreNotice: some View {
        Label("История не сохранится после закрытия приложения", systemImage: "exclamationmark.triangle.fill")
            .font(.footnote)
            .foregroundStyle(.orange)
    }

    /// Both weekly charts share the same axis, so a week is at the same place in each.
    private var weekDomain: [String] { summary.weeks.map { Self.weekLabel($0.weekStart) } }

    private static func weekLabel(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.twoDigits))
    }

    private var repsChart: some View {
        Chart(summary.weeks) { week in
            BarMark(
                x: .value("Неделя", Self.weekLabel(week.weekStart)),
                y: .value("Повторения", week.reps)
            )
            .foregroundStyle(Color.accentColor.gradient)
            .cornerRadius(6)
        }
        .chartXScale(domain: weekDomain)
        .frame(height: 200)
    }

    private var scoreChart: some View {
        Chart(summary.scorePoints) { point in
            LineMark(
                x: .value("Неделя", Self.weekLabel(point.weekStart)),
                y: .value("Оценка", point.score),
                series: .value("Отрезок", point.segment)
            )
            .foregroundStyle(Color.accentColor)
            PointMark(
                x: .value("Неделя", Self.weekLabel(point.weekStart)),
                y: .value("Оценка", point.score)
            )
            .foregroundStyle(Color.accentColor)
        }
        .chartXScale(domain: weekDomain)
        .chartYScale(domain: 0...100)
        .frame(height: 200)
    }

    @ViewBuilder
    private var issuesChart: some View {
        if summary.topIssues.isEmpty {
            Label("Ошибок не замечено", systemImage: "checkmark.circle.fill")
                .font(.subheadline)
                .foregroundStyle(.green)
        } else if typeSize.isAccessibilitySize {
            // The labels sit on the bars, where large text would not fit.
            ForEach(summary.topIssues) { issue in
                Text(verbatim: "\(issue.title) · \(CountText.reps(issue.reps))")
                    .font(.subheadline)
            }
        } else {
            Chart(summary.topIssues) { issue in
                BarMark(
                    x: .value("Повторения", issue.reps),
                    y: .value("Ошибка", issue.title),
                    height: 8
                )
                .foregroundStyle(Color.orange.gradient)
                .cornerRadius(4)
                .annotation(position: .top, alignment: .leading, spacing: 4) {
                    Text(verbatim: "\(issue.title) · \(CountText.reps(issue.reps))")
                        .font(.caption)
                        .fixedSize()
                }
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .frame(height: CGFloat(summary.topIssues.count) * 48)
        }
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Последние подходы")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            ForEach(history) { set in
                if let report = SetReport(snapshot: set) {
                    NavigationLink(value: report) { SetHistoryRow(set: set) }
                        .buttonStyle(.plain)
                } else {
                    SetHistoryRow(set: set)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct SetHistoryRow: View {
    let set: WorkoutSetSnapshot
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 12) {
            // Very large text needs the whole width.
            if !typeSize.isAccessibilitySize {
                ExerciseIcon(symbolName: set.exercise?.symbolName ?? "questionmark", size: 40, textStyle: .subheadline)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(set.exercise?.displayName ?? String(localized: "Неизвестное упражнение"))
                    .font(.subheadline.weight(.semibold))
                Text(verbatim: "\(CountText.reps(set.reps.count)) · \(set.date.formatted(.dateTime.day().month().hour().minute()))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ScoreBadge(score: set.score)
            if set.exercise != nil {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(12)
        .background(.background.secondary, in: .rect(cornerRadius: 14))
        .contentShape(.rect(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }
}

private struct StatTile: View {
    let title: LocalizedStringKey
    let value: String
    let symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: symbol)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Text(value)
                .font(.title.bold().monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.background.secondary, in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }
}

private struct ChartCard<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.background.secondary, in: .rect(cornerRadius: 20))
    }
}

#Preview("Data") {
    let sets = DemoData.sampleSets()
    NavigationStack {
        ProgressContent(summary: ProgressSummary(sets: sets, now: .now, calendar: .current), history: sets)
            .navigationTitle("Прогресс")
    }
}

#Preview("Empty") {
    ProgressContent(summary: ProgressSummary(sets: [], now: .now, calendar: .current), history: [])
}
