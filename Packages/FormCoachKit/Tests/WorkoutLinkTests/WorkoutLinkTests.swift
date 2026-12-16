import FormEngine
import Foundation
import Testing
@testable import WorkoutLink

private let now = Date(timeIntervalSince1970: 1_750_000_000)

private func state(
    reps: Int = 3, phase: LiveWorkoutState.Phase = .active, elapsed: TimeInterval = 20
) -> LiveWorkoutState {
    LiveWorkoutState(exercise: .squat, setNumber: 2, reps: reps, phase: phase, elapsed: elapsed, measuredAt: now)
}

@Suite struct LiveWorkoutStateTests {
    @Test func onlyActiveTimerRuns() {
        #expect(state().timerStart == now - 20)
        #expect(state(phase: .paused).timerStart == nil)
        #expect(state(phase: .preparing).timerStart == nil)
        #expect(state(phase: .finished(score: 90)).timerStart == nil)
    }

    @Test func contentIgnoresTheClock() {
        #expect(state(elapsed: 20).hasSameContent(as: state(elapsed: 25)))
        #expect(!state(reps: 3).hasSameContent(as: state(reps: 4)))
        #expect(!state().hasSameContent(as: state(phase: .paused)))
    }
}

@Suite struct WatchFeedTests {
    @Test(arguments: [
        LiveWorkoutState.Phase.preparing, .active, .paused, .resting(until: now + 60), .finished(score: 80),
    ])
    func messageSurvivesTheTrip(phase: LiveWorkoutState.Phase) throws {
        let message = WatchMessage(state: state(phase: phase), sentAt: now)
        // WatchConnectivity accepts property lists only.
        #expect(PropertyListSerialization.propertyList(message.dictionary, isValidFor: .binary))
        #expect(WatchMessage(dictionary: message.dictionary) == message)
    }

    @Test func endOfWorkoutIsAMessageToo() throws {
        let message = WatchMessage(state: nil, sentAt: now)
        #expect(WatchMessage(dictionary: message.dictionary) == message)
    }

    @Test func foreignMessageIsIgnored() {
        #expect(WatchMessage(dictionary: [:]) == nil)
        #expect(WatchMessage(dictionary: ["workout": Data("{}".utf8)]) == nil)
        #expect(WatchMessage(dictionary: ["workout": "text"]) == nil)
    }

    @Test func olderMessageDoesNotReplaceNewer() {
        var feed = WatchFeed()
        let received1 = feed.receive(WatchMessage(state: state(reps: 5), sentAt: now), now: now)
        #expect(received1)
        let received2 = feed.receive(WatchMessage(state: state(reps: 4), sentAt: now - 1), now: now)
        #expect(!received2)
        #expect(feed.state?.reps == 5)
        let received3 = feed.receive(WatchMessage(state: nil, sentAt: now + 1), now: now + 1)
        #expect(received3)
        #expect(feed.state == nil)
    }

    @Test func leftoverFromAnOldWorkoutIsNotShown() {
        var feed = WatchFeed()
        feed.receive(WatchMessage(state: state(), sentAt: now), now: now + WatchFeed.staleInterval)
        #expect(feed.state == nil)
        #expect(!feed.needsHeartRate)
    }

    @Test func heartRateIsMeasuredUntilTheResult() {
        var feed = WatchFeed()
        #expect(!feed.needsHeartRate)
        feed.receive(WatchMessage(state: state(phase: .paused), sentAt: now), now: now)
        #expect(feed.needsHeartRate)
        feed.receive(WatchMessage(state: state(phase: .finished(score: 90)), sentAt: now + 1), now: now + 1)
        #expect(!feed.needsHeartRate)
    }
}

@Suite struct WatchCommandTests {
    @Test(arguments: WatchCommand.allCases)
    func commandSurvivesTheTrip(command: WatchCommand) {
        #expect(WatchCommand(dictionary: command.dictionary) == command)
        // The two kinds of messages are never taken for each other.
        #expect(WatchMessage(dictionary: command.dictionary) == nil)
    }

    @Test func foreignMessageIsNotACommand() {
        #expect(WatchCommand(dictionary: ["command": "selfDestruct"]) == nil)
        #expect(WatchCommand(dictionary: WatchMessage(state: state(), sentAt: now).dictionary) == nil)
    }

    @Test func buttonsFollowTheSet() {
        #expect(state(phase: .preparing).commands == [.start])
        #expect(state().commands == [.pause, .finish])
        #expect(state(phase: .paused).commands == [.resume, .finish])
        #expect(state(reps: 0).commands == [.pause])
        #expect(state(phase: .resting(until: now + 60)).commands == [.start])
    }
}
