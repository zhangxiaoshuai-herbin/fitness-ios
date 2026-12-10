import XCTest
@testable import Fitness

final class WorkoutDraftTests: XCTestCase {
    @MainActor
    func testPersonalMovementSurvivesRelaunchAndCanSupplementOnlyTodaysPlan() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "state.json")
        let store = FitnessStore(stateURL: url)
        let day = Weekday.on(.now)
        let session = TrainingSession(name: "肩部训练", exercises: [Exercise(name: "器械肩推")])
        var plan = Plan()
        plan.fixed[day] = session
        XCTAssertTrue(store.savePlan(plan))
        let move = LibraryMovement(name: "肩位停留 A", area: "肩部", gear: "徒手", aliases: "", cue: "第 2 格", unit: "秒")
        XCTAssertNil(store.addPersonalMovement(move))
        let duplicate = LibraryMovement(name: "肩位停留ａ", area: "肩部", gear: "徒手", aliases: "", cue: "", unit: "次")
        XCTAssertNotNil(store.addPersonalMovement(duplicate))
        XCTAssertNotNil(store.addPersonalMovement(try XCTUnwrap(LibraryMovement.all.first)))
        let draft = try XCTUnwrap(store.openWorkout(session, withinPlan: true))
        XCTAssertNil(store.selectMovement(move, in: UUID()))
        XCTAssertEqual(store.selectMovement(move, in: draft.id), 1)
        XCTAssertEqual(store.selectMovement(move, in: draft.id), 1)
        let restored = FitnessStore(stateURL: url)
        XCTAssertEqual(restored.data.personalMovements?.map(\.name), [move.name])
        XCTAssertEqual(restored.plan.fixed[day], session)
        let resumed = try XCTUnwrap(restored.data.workoutDraft)
        XCTAssertEqual(resumed.exerciseIndex, 1)
        XCTAssertEqual(resumed.session.exercises.count, 2)
        XCTAssertEqual(resumed.session.exercises[1].unit, "秒")
        XCTAssertTrue(restored.addSet(SetRecord(exercise: move.name, reps: 35, kilograms: nil, timed: true,
                                                timeUnit: move.unit), to: draft.id, exerciseIndex: 1))
        let report = try XCTUnwrap(restored.finishWorkout(draft.id))
        XCTAssertEqual(report.activitySeconds, 35)
        XCTAssertEqual(report.weightedVolume, 0)
        XCTAssertTrue(restored.resetLocalData())
        XCTAssertNil(FitnessStore(stateURL: url).data.personalMovements)
    }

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
