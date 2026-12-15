import XCTest
@testable import Fitness

final class RestTimerTests: XCTestCase {
    @MainActor
    func testEditingActiveRestPreservesElapsedTimeAndOffPersists() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "state.json")
        let store = FitnessStore(stateURL: file)
        let workout = try XCTUnwrap(store.openWorkout(TrainingSession(name: "训练"), withinPlan: false))
        let set = SetRecord(exercise: "卧推", reps: 8, kilograms: 40)
        let start = Date(timeIntervalSinceReferenceDate: 1000)
        XCTAssertTrue(store.addSet(set, to: workout.id, exerciseIndex: 0, now: start))
        XCTAssertEqual(store.data.workoutDraft?.restEndsAt, start.addingTimeInterval(90))

        store.setRestSeconds(120, now: start.addingTimeInterval(20))
        let resumed = FitnessStore(stateURL: file)
        XCTAssertEqual(resumed.data.workoutDraft?.restEndsAt, start.addingTimeInterval(120))
        resumed.setRestSeconds(30, now: start.addingTimeInterval(40))
        XCTAssertNil(resumed.data.workoutDraft?.restEndsAt)
        resumed.setRestSeconds(60, now: start.addingTimeInterval(41))
        XCTAssertNil(resumed.data.workoutDraft?.restEndsAt)
        XCTAssertTrue(resumed.addSet(set, to: workout.id, exerciseIndex: 0, now: start.addingTimeInterval(50)))
        XCTAssertEqual(resumed.data.workoutDraft?.restEndsAt, start.addingTimeInterval(110))
        resumed.setRestSeconds(0, now: start.addingTimeInterval(55))
        let disabled = FitnessStore(stateURL: file)
        XCTAssertEqual(disabled.data.restSeconds, 0)
        XCTAssertTrue(disabled.addSet(set, to: workout.id, exerciseIndex: 0, now: start.addingTimeInterval(90)))
        XCTAssertNil(disabled.data.workoutDraft?.restEndsAt)
    }

    @MainActor
    func testOneOffChangesPersistButDoNotAlterLaterRestOrReviveExpiredTimers() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "state.json")
        let store = FitnessStore(stateURL: file)
        let id = try XCTUnwrap(store.openWorkout(TrainingSession(name: "训练"), withinPlan: false)).id
        let start = Date(timeIntervalSinceReferenceDate: 1000)
        let set = SetRecord(exercise: "卧推", reps: 8, kilograms: 40)
        XCTAssertTrue(store.addSet(set, to: id, exerciseIndex: 0, now: start))
        XCTAssertFalse(store.adjustCurrentRest(in: UUID(), by: 15, now: start))
        XCTAssertTrue(store.adjustCurrentRest(in: id, by: 15, now: start.addingTimeInterval(20)))
        let resumed = FitnessStore(stateURL: file)
        XCTAssertEqual(resumed.data.workoutDraft?.restEndsAt, start.addingTimeInterval(105))
        XCTAssertEqual(resumed.data.restSeconds ?? 90, 90)
        resumed.setRestSeconds(120, now: start.addingTimeInterval(45))
        XCTAssertEqual(resumed.data.workoutDraft?.restEndsAt, start.addingTimeInterval(135))
        XCTAssertTrue(resumed.adjustCurrentRest(in: id, by: -15, now: start.addingTimeInterval(122)))
        XCTAssertNil(resumed.data.workoutDraft?.restEndsAt)
        XCTAssertTrue(resumed.addSet(set, to: id, exerciseIndex: 0, now: start.addingTimeInterval(150)))
        XCTAssertEqual(resumed.data.workoutDraft?.restEndsAt, start.addingTimeInterval(270))
        XCTAssertFalse(resumed.adjustCurrentRest(in: id, by: 15, now: start.addingTimeInterval(271)))
        XCTAssertTrue(resumed.addSet(SetRecord(exercise: "平板支撑", reps: 30, kilograms: nil, timed: true,
                                               timeUnit: "秒"), to: id, exerciseIndex: 0, now: start.addingTimeInterval(300)))
        XCTAssertNil(resumed.data.workoutDraft?.restEndsAt)
    }

    @MainActor
    func testCorrectEarlierSetsWithoutResettingRestOrLosingVideoLink() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "state.json")
        let store = FitnessStore(stateURL: file)
        let id = try XCTUnwrap(store.openWorkout(TrainingSession(name: "训练"), withinPlan: false)).id
        let timed = SetRecord(exercise: "平板支撑", reps: 30, kilograms: nil, timed: true, timeUnit: "秒")
        let first = SetRecord(exercise: "卧推", reps: 8, kilograms: 40, videoClipID: UUID())
        let second = SetRecord(exercise: "卧推", reps: 10, kilograms: 35)
        for entry in [timed, first, second] { XCTAssertTrue(store.addSet(entry, to: id, exerciseIndex: 0)) }
        let deadline = try XCTUnwrap(store.data.workoutDraft?.restEndsAt)
        XCTAssertFalse(store.correctSet(timed, in: id, amount: 31, kilograms: 2, duringWorkout: true))
        XCTAssertFalse(store.correctSet(first, in: id, amount: 0, kilograms: 40, duringWorkout: true))
        XCTAssertFalse(store.correctSet(first, in: UUID(), amount: 10, kilograms: nil, duringWorkout: true))
        XCTAssertTrue(store.correctSet(timed, in: id, amount: 31, kilograms: nil, duringWorkout: true))
        XCTAssertTrue(store.correctSet(first, in: id, amount: 7, kilograms: 42.5, duringWorkout: true))
        XCTAssertFalse(store.correctSet(first, in: id, amount: 9, kilograms: 31, duringWorkout: true))
        let resumed = FitnessStore(stateURL: file)
        let draft = try XCTUnwrap(resumed.data.workoutDraft)
        XCTAssertEqual(draft.restEndsAt, deadline)
        XCTAssertEqual(draft.sets.map(\.reps), [31,7,10])
        XCTAssertEqual(draft.sets[0].unit, "秒")
        XCTAssertEqual(draft.sets[1].kilograms, 42.5)
        XCTAssertEqual(draft.sets[1].videoClipID, first.videoClipID)
        XCTAssertEqual(draft.sets[1].id, first.id)
        XCTAssertEqual(draft.sets[2], second)
        XCTAssertEqual(resumed.finishWorkout(id)?.sets, draft.sets)
        XCTAssertFalse(resumed.correctSet(second, in: id, amount: 9, kilograms: 20, duringWorkout: true))
    }
}
