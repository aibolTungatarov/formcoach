import Foundation
import FormEngine
import SwiftData
import Testing
@testable import Persistence

@Suite struct TrainingStatsTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Almaty")!
        calendar.firstWeekday = 2
        return calendar
    }()

    /// June 2025; the 18th is a Wednesday and the 16th a Monday.
    private func date(_ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2025, month: 6, day: day, hour: hour))!
    }

    private func stats(_ dates: [Date], now: Date, reps: Int = 10) -> TrainingStats {
        TrainingStats(
            sets: dates.map { .init(date: $0, reps: reps, duration: 30) }, now: now, calendar: calendar
        )
    }

    @Test func currentWeek() {
        let stats = stats([date(15, 23), date(16, 0), date(18, 9), date(18, 10)], now: date(18))
        #expect(stats.setsThisWeek == 3)
        #expect(stats.repsThisWeek == 30)
        #expect(stats.durationThisWeek == 90)
        #expect(stats.trainedDays == [true, false, true, false, false, false, false])
        #expect(stats.todayIndex == 2)
    }

    @Test func streakCountsWeeksInARow() {
        #expect(stats([], now: date(18)).weekStreak == 0)
        #expect(stats([date(18, 9)], now: date(18)).weekStreak == 1)
        #expect(stats([date(18, 9), date(10), date(2)], now: date(18)).weekStreak == 3)
        // The week of the 9th is missing.
        #expect(stats([date(18, 9), date(2)], now: date(18)).weekStreak == 1)
    }

    @Test func currentWeekWithoutTrainingKeepsTheStreak() {
        #expect(stats([date(10), date(2)], now: date(18)).weekStreak == 2)
        // A whole week was missed.
        #expect(stats([date(2)], now: date(18)).weekStreak == 0)
    }

    @Test func emptyAndFutureSetsDoNotCount() {
        #expect(stats([date(18, 9)], now: date(18), reps: 0).weekStreak == 0)
        #expect(stats([date(19)], now: date(18)).repsThisWeek == 0)
    }

    @Test func timelineChangesAtMidnight() throws {
        let sunday = date(22, 20)
        let timeline = TrainingTimeline(
            facts: [.init(date: date(22, 10), reps: 12, duration: 40)], now: sunday, calendar: calendar
        )
        #expect(timeline.entries.map(\.date) == [sunday, date(23, 0)])
        #expect(timeline.refreshDate == date(23, 0))
        #expect(timeline.entries[0].stats?.repsThisWeek == 12)
        // A new week has begun, the streak goes on.
        #expect(timeline.entries[1].stats?.repsThisWeek == 0)
        #expect(timeline.entries[1].stats?.weekStreak == 1)
    }

    @Test func unreadableStoreIsNotShownAsZero() {
        let timeline = TrainingTimeline(facts: nil, now: date(18), calendar: calendar)
        #expect(timeline.entries.count == 2)
        #expect(timeline.entries.allSatisfy { $0.stats == nil })
    }
}

@MainActor
@Suite struct StoreLocationTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private var location: StoreLocation {
        StoreLocation(
            privateURL: root.appending(path: "private/default.store"), groupContainer: root.appending(path: "group")
        )
    }

    private func saveSet(in container: ModelContainer) throws {
        let recorder = WorkoutRecorder(context: container.mainContext, exercise: .squat)
        recorder.record([.repCompleted(RepResult(
            summary: RepSummary(index: 1, startTime: 0, endTime: 2, minMetric: 80), issues: []
        ))])
        try recorder.finish(duration: 10)
    }

    private func setCount(_ url: URL) throws -> Int {
        try ModelContext(PersistenceController.makeContainer(url: url)).fetchCount(FetchDescriptor<ExerciseSet>())
    }

    @Test func newInstallStartsInTheGroup() throws {
        let url = location.prepareForApp()
        #expect(url == location.sharedURL)
        try saveSet(in: PersistenceController.makeContainer(url: url))
        #expect(location.prepareForApp() == url)
        #expect(try setCount(url) == 1)
    }

    @Test func withoutTheGroupThePrivateStoreIsUsed() {
        let location = StoreLocation(privateURL: root.appending(path: "private/default.store"), groupContainer: nil)
        #expect(location.prepareForApp() == location.privateURL)
        #expect(location.sharedURL == nil)
    }

    /// The container stays open, so the set is still in the write-ahead log, as after a crash.
    @Test func existingHistoryIsCopiedAndKept() throws {
        try FileManager.default.createDirectory(
            at: location.privateURL.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        let old = try PersistenceController.makeContainer(url: location.privateURL)
        try saveSet(in: old)

        let url = location.prepareForApp()
        #expect(url == location.sharedURL)
        #expect(try setCount(url) == 1)
        #expect(try old.mainContext.fetchCount(FetchDescriptor<ExerciseSet>()) == 1)

        // The second launch doesn't overwrite what was added since.
        try saveSet(in: PersistenceController.makeContainer(url: url))
        #expect(location.prepareForApp() == url)
        #expect(try setCount(url) == 2)
    }

    @Test func emptyFolderFromAnInterruptedLaunchIsReplaced() throws {
        let files = FileManager.default
        let directory = try #require(location.sharedURL).deletingLastPathComponent()
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        try files.createDirectory(
            at: location.privateURL.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        let old = try PersistenceController.makeContainer(url: location.privateURL)
        try saveSet(in: old)
        #expect(location.prepareForApp() == location.sharedURL)
        #expect(try setCount(#require(location.sharedURL)) == 1)
    }

    @Test func unreadableStoreStaysWhereItIs() throws {
        let files = FileManager.default
        let directory = location.privateURL.deletingLastPathComponent()
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        let garbage = Data(repeating: 7, count: 5000)
        try garbage.write(to: location.privateURL)

        #expect(location.prepareForApp() == location.privateURL)
        #expect(try Data(contentsOf: location.privateURL) == garbage)
        let parent = try #require(location.sharedURL).deletingLastPathComponent().deletingLastPathComponent()
        #expect(try files.contentsOfDirectory(atPath: parent.path).isEmpty)
    }

    @Test func extensionReadsButNeverCreates() throws {
        #expect(try PersistenceController.makeReadOnlyContainer(at: location) == nil)
        #expect(!FileManager.default.fileExists(atPath: root.appending(path: "group").path))

        let url = location.prepareForApp()
        try saveSet(in: PersistenceController.makeContainer(url: url))
        let container = try #require(try PersistenceController.makeReadOnlyContainer(at: location))
        #expect(try TrainingStats.facts(in: ModelContext(container)).map(\.reps) == [1])
    }
}

@MainActor
@Suite struct WorkoutSessionSnapshotTests {
    @Test func sessionOfASetAndNextSetNumber() throws {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let context = container.mainContext
        let start = Date(timeIntervalSince1970: 1_750_000_000)
        #expect(try WorkoutRecorder.upcomingSetNumber(at: start, in: context) == 1)

        var ids: [UUID] = []
        for offset in [0.0, 120] {
            let recorder = WorkoutRecorder(context: context, exercise: .lunge, startedAt: start + offset)
            recorder.record([.repCompleted(RepResult(
                summary: RepSummary(index: 1, startTime: 0, endTime: 2, minMetric: 80), issues: []
            ))])
            ids.append(try #require(try recorder.finish(endedAt: start + offset + 30, duration: 25)).id)
        }
        let repository = WorkoutRepository(context: context)
        let session = try #require(try repository.session(containingSet: ids[0]))
        #expect(session.sets.map(\.id) == ids)
        #expect(session.startedAt == start)
        #expect(session.endedAt == start + 150)
        #expect(try repository.session(containingSet: UUID()) == nil)
        #expect(try WorkoutRecorder.upcomingSetNumber(at: start + 300, in: context) == 3)
        #expect(try WorkoutRecorder.upcomingSetNumber(at: start + 150 + WorkoutRecorder.sessionGap, in: context) == 1)
    }
}
