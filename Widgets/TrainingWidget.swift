import FormEngine
import Persistence
import SwiftUI
import WidgetKit

struct TrainingEntry: TimelineEntry {
    let date: Date
    let stats: TrainingStats?

    /// For the widget gallery.
    static func sample(_ date: Date = .now) -> TrainingEntry {
        let day: TimeInterval = 24 * 60 * 60
        let sets = [0.0, 0, 2, 7, 9, 15].map {
            TrainingStats.SetFact(date: date.addingTimeInterval(-$0 * day), reps: 12, duration: 45)
        }
        return TrainingEntry(date: date, stats: TrainingStats(sets: sets, now: date, calendar: .current))
    }
}

struct TrainingProvider: TimelineProvider {
    func placeholder(in context: Context) -> TrainingEntry { .sample() }

    func getSnapshot(in context: Context, completion: @escaping (TrainingEntry) -> Void) {
        completion(context.isPreview ? .sample() : entries(TrainingTimeline.load())[0])
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TrainingEntry>) -> Void) {
        let timeline = TrainingTimeline.load()
        completion(Timeline(entries: entries(timeline), policy: .after(timeline.refreshDate)))
    }

    private func entries(_ timeline: TrainingTimeline) -> [TrainingEntry] {
        timeline.entries.map { TrainingEntry(date: $0.date, stats: $0.stats) }
    }
}

struct TrainingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "training", provider: TrainingProvider()) { entry in
            TrainingWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Тренировки")
        .description("Серия недель подряд и повторения за эту неделю.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}

struct TrainingWidgetView: View {
    let entry: TrainingEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let stats = entry.stats {
            switch family {
            case .accessoryCircular: circular(stats)
            case .accessoryRectangular: rectangular(stats)
            case .systemMedium:
                HStack(spacing: 16) {
                    streak(stats)
                    Divider()
                    week(stats)
                }
            default:
                VStack(alignment: .leading, spacing: 8) {
                    streak(stats)
                    week(stats)
                }
            }
        } else {
            switch family {
            case .accessoryCircular: Image(systemName: "figure.strengthtraining.functional")
            default:
                VStack(alignment: .leading, spacing: 6) {
                    Image(systemName: "figure.strengthtraining.functional").foregroundStyle(.tint)
                    Text("Открой FormCoach и сделай первый подход")
                        .font(.caption)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func streak(_ stats: TrainingStats) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Label {
                Text("\(stats.weekStreak)")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
            } icon: {
                Image(systemName: "flame.fill").foregroundStyle(stats.weekStreak > 0 ? .orange : .secondary)
            }
            .font(.title3)
            Text("\(RussianPlural.form(stats.weekStreak, one: "неделя", few: "недели", many: "недель")) подряд")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func week(_ stats: TrainingStats) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(stats.repsThisWeek) \(RussianPlural.reps(stats.repsThisWeek))")
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text("на этой неделе")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 4) {
                ForEach(Array(stats.trainedDays.enumerated()), id: \.offset) { index, isTrained in
                    Circle()
                        .fill(isTrained ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary))
                        .overlay { if index == stats.todayIndex { Circle().strokeBorder(.tint, lineWidth: 1.5) } }
                        .frame(width: 12, height: 12)
                }
            }
            .accessibilityLabel("Дней с тренировкой: \(stats.trainedDays.count { $0 })")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func circular(_ stats: TrainingStats) -> some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Image(systemName: "flame.fill").font(.caption)
                Text("\(stats.weekStreak)").font(.title2.bold())
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Недель подряд: \(stats.weekStreak)")
    }

    private func rectangular(_ stats: TrainingStats) -> some View {
        VStack(alignment: .leading) {
            Label("\(stats.weekStreak) \(RussianPlural.form(stats.weekStreak, one: "неделя", few: "недели", many: "недель")) подряд", systemImage: "flame.fill")
                .font(.headline)
            Text("\(stats.repsThisWeek) \(RussianPlural.reps(stats.repsThisWeek)) за неделю")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview(as: .systemSmall) {
    TrainingWidget()
} timeline: {
    TrainingEntry.sample()
    TrainingEntry(date: .now, stats: nil)
}
