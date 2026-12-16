import Foundation
import FormEngine
import SwiftData

/// Collects the reps of one set from FormEngine events and saves the set when it ends.
///
/// Use one recorder per set. Sessions are grouped by time: the set joins the session of the
/// latest saved set if that set ended less than `sessionGap` before this one starts; otherwise
/// a new session is created.
@MainActor
public final class WorkoutRecorder {
    /// Rest longer than this starts a new `WorkoutSession`.
    public static let sessionGap: TimeInterval = 60 * 60

    private enum State {
        case recording
        case finished(ExerciseSet?)
    }

    private let context: ModelContext
    private let exercise: Exercise
    private let startedAt: Date
    private var reps: [RepResult] = []
    private var state = State.recording

    public init(context: ModelContext, exercise: Exercise, startedAt: Date = .now) {
        self.context = context
        self.exercise = exercise
        self.startedAt = startedAt
    }

    /// Adds completed reps; other events carry nothing to store, because a rep already
    /// contains its issues. Ignored once the set is finished.
    public func record(_ events: [FormEvent]) {
        guard case .recording = state else { return }
        for case .repCompleted(let rep) in events {
            reps.append(rep)
        }
    }

    /// Saves the set and returns it, or returns `nil` and saves nothing when there are no reps.
    ///
    /// Idempotent: later calls return the first result and ignore their arguments. If saving
    /// throws, nothing is left in the context and the call can be repeated.
    /// - Parameter duration: active time in seconds, without pauses.
    @discardableResult
    public func finish(endedAt: Date = .now, duration: TimeInterval) throws -> ExerciseSet? {
        if case .finished(let saved) = state { return saved }
        guard !reps.isEmpty else {
            state = .finished(nil)
            return nil
        }

        // The wall clock may be moved back during a set.
        let endedAt = max(startedAt, endedAt)
        let existing = try Self.sessionToContinue(at: startedAt, in: context)
        let previousEnd = existing?.endedAt
        let session = existing ?? WorkoutSession(startedAt: startedAt)
        if existing == nil { context.insert(session) }

        let set = ExerciseSet(
            exercise: exercise,
            order: (session.sets.map(\.order).max() ?? -1) + 1,
            startedAt: startedAt,
            endedAt: endedAt,
            duration: duration.isFinite ? max(0, duration) : 0,
            score: TechniqueScoring.score(reps: reps)
        )
        context.insert(set)
        set.session = session
        set.reps = makeRecords()
        session.endedAt = max(previousEnd ?? endedAt, endedAt)

        do {
            try context.save()
        } catch {
            // Undo only our own changes: the context may hold someone else's.
            context.delete(set)
            if existing == nil {
                context.delete(session)
            } else {
                session.endedAt = previousEnd
            }
            throw error
        }
        state = .finished(set)
        return set
    }

    /// Reps are numbered by arrival, so an analyzer reset in the middle of a set can't produce
    /// duplicate numbers. Pose timeline times are stored relative to the first rep.
    private func makeRecords() -> [RepRecord] {
        let origin = reps.first?.summary.startTime ?? 0
        return reps.enumerated().map { offset, rep in
            RepRecord(
                index: offset + 1,
                startTime: max(0, rep.summary.startTime - origin),
                duration: max(0, rep.summary.duration),
                score: TechniqueScoring.score(rep: rep),
                issueRawValues: rep.issues.map(\.rawValue)
            )
        }
    }

    /// 1-based number within its workout of a set that starts at `date`.
    public static func upcomingSetNumber(at date: Date = .now, in context: ModelContext) throws -> Int {
        (try sessionToContinue(at: date, in: context)?.sets.count ?? 0) + 1
    }

    private static func sessionToContinue(at startedAt: Date, in context: ModelContext) throws -> WorkoutSession? {
        var descriptor = FetchDescriptor<ExerciseSet>(
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        guard let last = try context.fetch(descriptor).first, let session = last.session else { return nil }
        let lastEnd = last.endedAt ?? last.startedAt
        // A set dated before the latest one (the clock was moved back) gets its own session.
        guard startedAt >= last.startedAt, startedAt.timeIntervalSince(lastEnd) < sessionGap else {
            return nil
        }
        return session
    }
}
