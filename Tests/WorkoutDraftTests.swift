import XCTest
@testable import Fitness

final class WorkoutDraftTests: XCTestCase {
    @MainActor
    func testRelaunchResumesSetsAndClipsAndFinishesOnlyOnce() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "state.json")
        let session = TrainingSession(name: "胸背训练")
        let first = FitnessStore(stateURL: url)
        let draft = try XCTUnwrap(first.openWorkout(session, withinPlan: false))
        let record = SetRecord(exercise: "哑铃划船", reps: 10, kilograms: 12)
        XCTAssertTrue(first.addSet(record, to: draft.id, exerciseIndex: 0))
        let movie = folder.appending(path: "capture.mov")
        try Data([1]).write(to: movie)
        XCTAssertTrue(first.saveClip(file: movie, station: "深蹲架", workoutID: draft.id))

        let reopened = FitnessStore(stateURL: url)
        let resume = try XCTUnwrap(reopened.openWorkout(TrainingSession(name: "另一次训练"), withinPlan: true))
        XCTAssertEqual(resume.id, draft.id)
        XCTAssertEqual(resume.session, session)
        XCTAssertEqual(resume.sets, [record])
        let finished = try XCTUnwrap(reopened.finishWorkout(resume.id))
        XCTAssertEqual(finished.sets, [record])
        XCTAssertEqual(finished.capturedClips, 1)
        XCTAssertEqual(finished.date, resume.startedAt)
        let final = FitnessStore(stateURL: url)
        XCTAssertNil(final.data.workoutDraft)
        XCTAssertEqual(final.finishWorkout(resume.id)?.id, finished.id)
        XCTAssertEqual(final.data.logs.count, 1)
        XCTAssertEqual(final.clips.first?.workoutID, finished.id)
    }

    @MainActor
    func testDiscardAndUndoCannotModifyAnotherWorkout() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "state.json")
        let store = FitnessStore(stateURL: url)
        let session = TrainingSession(name: "自由训练")
        let a = try XCTUnwrap(store.openWorkout(session, withinPlan: false))
        let set = SetRecord(exercise: "步行", reps: 10, kilograms: nil, timed: true)
        XCTAssertNil(store.finishWorkout(a.id))
        XCTAssertTrue(store.addSet(set, to: a.id, exerciseIndex: 0))
        XCTAssertTrue(store.undoSet(in: a.id))
        XCTAssertTrue(store.discardWorkout(a.id))
        let b = try XCTUnwrap(store.openWorkout(session, withinPlan: false))
        XCTAssertNotEqual(a.id, b.id)
        XCTAssertFalse(store.addSet(set, to: a.id, exerciseIndex: 0))
        XCTAssertFalse(store.undoSet(in: a.id))
        XCTAssertFalse(store.discardWorkout(a.id))
        XCTAssertEqual(store.data.workoutDraft?.id, b.id)
        XCTAssertTrue(FitnessStore(stateURL: url).data.logs.isEmpty)
    }
}
