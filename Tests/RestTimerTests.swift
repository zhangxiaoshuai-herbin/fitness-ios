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
}
