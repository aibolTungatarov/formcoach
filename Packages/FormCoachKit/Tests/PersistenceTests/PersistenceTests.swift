import Foundation
import FormEngine
import SwiftData
import Testing
@testable import Persistence

private let start = Date(timeIntervalSince1970: 1_750_000_000)

private func completed(_ index: Int, at time: TimeInterval, _ issues: [FormIssue] = []) -> FormEvent {
    .repCompleted(RepResult(
        summary: RepSummary(index: index, startTime: time, endTime: time + 2, minMetric: 80),
        issues: issues
    ))
}

@MainActor
@Suite struct WorkoutRecorderTests {
    let container: ModelContainer
    var context: ModelContext { container.mainContext }

    init() throws {
        container = try PersistenceController.makeContainer(inMemory: true)
    }

    @discardableResult
    private func saveSet(startedAt: Date, length: TimeInterval = 60, exercise: Exercise = .squat) throws -> ExerciseSet {
        let recorder = WorkoutRecorder(context: context, exercise: exercise, startedAt: startedAt)
        recorder.record([completed(1, at: 0)])
        return try #require(try recorder.finish(endedAt: startedAt.addingTimeInterval(length), duration: length))
    }

    private func count<T: PersistentModel>(_ type: T.Type) throws -> Int {
        // A fresh context sees only what was really saved.
        try ModelContext(container).fetchCount(FetchDescriptor<T>())
    }

    @Test func eventsBecomeSavedSet() throws {
        let recorder = WorkoutRecorder(context: context, exercise: .squat, startedAt: start)
        recorder.record([.repStarted(index: 1), .reachedBottom(metric: 80), completed(1, at: 100)])
        recorder.record([.issue(.kneesCaveIn), completed(2, at: 103.5, [.insufficientDepth, .kneesCaveIn])])
        recorder.record([.issue(.bodyNotVisible), .repStarted(index: 3)])
        try recorder.finish(endedAt: start.addingTimeInterval(30), duration: 25)

        let set = try #require(try ModelContext(container).fetch(FetchDescriptor<ExerciseSet>()).first)
        #expect(set.exercise == .squat)
        #expect(set.startedAt == start)
        #expect(set.endedAt == start.addingTimeInterval(30))
        #expect(set.duration == 25)
        #expect(set.score == 73) // (100 + 45) / 2 = 72.5
        #expect(set.coachSummary == nil)
        #expect(set.session?.startedAt == start)
        #expect(set.session?.endedAt == start.addingTimeInterval(30))

        let reps = set.sortedReps
        #expect(reps.map(\.index) == [1, 2])
        #expect(reps.map(\.startTime) == [0, 3.5])
        #expect(reps.map(\.duration) == [2, 2])
        #expect(reps.map(\.score) == [100, 45])
        #expect(reps.map(\.issueRawValues) == [[], ["insufficientDepth", "kneesCaveIn"]])
    }

    @Test func noRepsSavesNothing() throws {
        let recorder = WorkoutRecorder(context: context, exercise: .lunge, startedAt: start)
        recorder.record([.repStarted(index: 1), .issue(.torsoTooFarForward)])
        #expect(try recorder.finish(endedAt: start, duration: 10) == nil)
        #expect(try recorder.finish(endedAt: start, duration: 10) == nil)
        #expect(try count(ExerciseSet.self) == 0)
        #expect(try count(WorkoutSession.self) == 0)
    }

    @Test func finishIsIdempotent() throws {
        let recorder = WorkoutRecorder(context: context, exercise: .squat, startedAt: start)
        recorder.record([completed(1, at: 0)])
        let first = try recorder.finish(endedAt: start.addingTimeInterval(10), duration: 10)
        recorder.record([completed(2, at: 3)])
        let second = try recorder.finish(endedAt: start.addingTimeInterval(99), duration: 99)

        #expect(first != nil)
        #expect(first?.id == second?.id)
        #expect(second?.duration == 10)
        #expect(try count(ExerciseSet.self) == 1)
        #expect(try count(RepRecord.self) == 1)
    }

    @Test func repeatedAnalyzerIndicesAreRenumbered() throws {
        let recorder = WorkoutRecorder(context: context, exercise: .squat, startedAt: start)
        recorder.record([completed(1, at: 0), completed(2, at: 3), completed(1, at: 6)])
        let set = try recorder.finish(endedAt: start.addingTimeInterval(10), duration: 10)
        #expect(set?.sortedReps.map(\.index) == [1, 2, 3])
    }

    @Test(arguments: [(60.0, true), (3599, true), (3600, false), (90_000, false)])
    func sessionGrouping(rest: TimeInterval, sameSession: Bool) throws {
        let first = try saveSet(startedAt: start, length: 60)
        let second = try saveSet(startedAt: start.addingTimeInterval(60 + rest), exercise: .pushUp)
        #expect((first.session?.id == second.session?.id) == sameSession)
        #expect(second.order == (sameSession ? 1 : 0))
        #expect(second.session?.endedAt == second.endedAt)
        #expect(try count(WorkoutSession.self) == (sameSession ? 1 : 2))
    }

    /// The gap is counted from the latest set, not from the start of the session.
    @Test func longSessionKeepsGrowing() throws {
        for index in 0..<5 {
            try saveSet(startedAt: start.addingTimeInterval(Double(index) * 2400))
        }
        let sessions = try context.fetch(FetchDescriptor<WorkoutSession>())
        #expect(sessions.count == 1)
        #expect(sessions.first?.sets.map(\.order).sorted() == [0, 1, 2, 3, 4])
        #expect(sessions.first?.totalReps == 5)
    }

    @Test func clockMovedBack() throws {
        let first = try saveSet(startedAt: start)
        let second = try saveSet(startedAt: start.addingTimeInterval(-600), length: -5)
        #expect(first.session?.id != second.session?.id)
        #expect(second.endedAt == second.startedAt)
        #expect(second.duration == 0)
    }

    @Test func deletingSessionCascades() throws {
        let set = try saveSet(startedAt: start)
        try saveSet(startedAt: start.addingTimeInterval(100))
        try saveSet(startedAt: start.addingTimeInterval(100_000))
        context.delete(try #require(set.session))
        try context.save()
        #expect(try count(WorkoutSession.self) == 1)
        #expect(try count(ExerciseSet.self) == 1)
        #expect(try count(RepRecord.self) == 1)
    }

    @Test func deletingSetKeepsSession() throws {
        let set = try saveSet(startedAt: start)
        context.delete(set)
        try context.save()
        #expect(try count(WorkoutSession.self) == 1)
        #expect(try count(RepRecord.self) == 0)
    }
}

@MainActor
@Suite struct WorkoutRepositoryTests {
    let container: ModelContainer
    let repository: WorkoutRepository

    init() throws {
        container = try PersistenceController.makeContainer(inMemory: true)
        repository = WorkoutRepository(context: container.mainContext)
    }

    @discardableResult
    private func saveSet(offset: TimeInterval, _ issues: [[FormIssue]] = [[]]) throws -> UUID {
        let recorder = WorkoutRecorder(
            context: container.mainContext, exercise: .squat, startedAt: start.addingTimeInterval(offset)
        )
        recorder.record(issues.enumerated().map { completed($0.offset + 1, at: Double($0.offset) * 3, $0.element) })
        return try #require(try recorder.finish(endedAt: start.addingTimeInterval(offset + 30), duration: 30)).id
    }

    @Test func recentSetsAreNewestFirstAndLimited() throws {
        let ids = try [0, 100, 200].map { try saveSet(offset: $0) }
        #expect(try repository.recentSets(limit: 2).map(\.id) == [ids[2], ids[1]])
        #expect(try repository.recentSets(limit: 10).count == 3)
        #expect(try repository.recentSets(limit: 0).isEmpty)
        #expect(try repository.sets(since: start.addingTimeInterval(100)).map(\.id) == [ids[2], ids[1]])
    }

    @Test func snapshotCopiesSet() throws {
        let id = try saveSet(offset: 0, [[.kneesCaveIn], [], [.kneesCaveIn, .insufficientDepth]])
        let snapshot = try #require(try repository.set(id: id))
        #expect(snapshot.exercise == .squat)
        #expect(snapshot.date == start)
        #expect(snapshot.duration == 30)
        #expect(snapshot.score == 70)
        #expect(snapshot.reps.map(\.index) == [1, 2, 3])
        #expect(snapshot.reps.map(\.score) == [65, 100, 45])
        #expect(snapshot.reps.map(\.issues) == [[.kneesCaveIn], [], [.kneesCaveIn, .insufficientDepth]])
        #expect(snapshot.issueCounts == [
            .init(rawValue: "kneesCaveIn", count: 2),
            .init(rawValue: "insufficientDepth", count: 1),
        ])
        #expect(try repository.set(id: UUID()) == nil)
    }

    @Test func coachSummaryIsSaved() throws {
        let id = try saveSet(offset: 0)
        try repository.saveCoachSummary("Отлично", forSet: id)
        let other = WorkoutRepository(context: ModelContext(container))
        #expect(try other.set(id: id)?.coachSummary == "Отлично")

        let missing = UUID()
        #expect(throws: WorkoutRepositoryError.setNotFound(missing)) {
            try repository.saveCoachSummary("?", forSet: missing)
        }
    }

    @Test func unknownRawValuesSurvive() throws {
        let set = ExerciseSet(exercise: .squat, startedAt: start, score: 55)
        set.exerciseRawValue = "burpee"
        container.mainContext.insert(set)
        set.reps = [RepRecord(index: 1, startTime: 0, duration: 2, score: 55, issueRawValues: ["elbowsFlare", "kneesCaveIn"])]
        try container.mainContext.save()

        let snapshot = try #require(try repository.recentSets(limit: 1).first)
        #expect(snapshot.exercise == nil)
        #expect(snapshot.exerciseRawValue == "burpee")
        #expect(snapshot.score == 55)
        #expect(snapshot.reps.first?.issues == [.kneesCaveIn])
        #expect(snapshot.reps.first?.issueRawValues == ["elbowsFlare", "kneesCaveIn"])
        #expect(snapshot.issueCounts.map(\.rawValue) == ["elbowsFlare", "kneesCaveIn"])
        #expect(snapshot.issueCounts.first?.issue == nil)
    }
}

@MainActor
@Suite struct PersistenceControllerTests {
    private func temporaryURL() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).store")
    }

    @Test func dataSurvivesReopening() throws {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            let container = try PersistenceController.makeContainer(url: url)
            let recorder = WorkoutRecorder(context: container.mainContext, exercise: .pushUp, startedAt: start)
            recorder.record([completed(1, at: 0)])
            try recorder.finish(endedAt: start, duration: 5)
        }
        let reopened = try PersistenceController.makeContainer(url: url)
        #expect(try WorkoutRepository(context: reopened.mainContext).recentSets().map(\.exercise) == [.pushUp])
    }

    @Test func unreadableStoreThrowsAndIsKept() throws {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let garbage = Data(repeating: 0x41, count: 8192)
        try garbage.write(to: url)
        #expect(throws: (any Error).self) { try PersistenceController.makeContainer(url: url) }
        #expect(try Data(contentsOf: url) == garbage)
    }
}
