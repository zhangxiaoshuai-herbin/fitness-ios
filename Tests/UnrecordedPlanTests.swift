import XCTest
@testable import Fitness

final class UnrecordedPlanTests: XCTestCase {
    func testConsumesRecordedSlotsInOrderWithNormalizedMovementAndExactUnit() throws {
        let goals = [
            Exercise(name: "Squat", sets: 2, reps: 10, kilograms: 30),
            Exercise(name: "提踵", sets: 2, reps: 15),
            Exercise(name: "SQUAT", sets: 3, reps: 6, kilograms: 45),
            Exercise(name: "支撑", sets: 1, reps: 30, timed: true, timeUnit: "秒"),
            Exercise(name: "支撑", sets: 2, reps: 1, timed: true, timeUnit: "分钟")
        ]
        let sets = [
            SetRecord(exercise: " Ｓｑｕａｔ ", reps: 4, kilograms: 25),
            SetRecord(exercise: "squat", reps: 10, kilograms: nil),
            SetRecord(exercise: "Squat", reps: 16, kilograms: 45),
            SetRecord(exercise: "站姿提踵", reps: 30, kilograms: nil),
            SetRecord(exercise: "支撑", reps: 60, kilograms: nil, timed: true, timeUnit: "秒"),
            SetRecord(exercise: "支撑", reps: 5, kilograms: nil, timed: true, timeUnit: "秒"),
            SetRecord(exercise: "加练", reps: 10, kilograms: nil)
        ]
        let log = WorkoutLog(date: .now, name: "腿日", sets: sets, withinPlan: true, plannedExercises: goals)
        let preview = try XCTUnwrap(log.unrecordedSession)
        XCTAssertEqual(preview.exercises.map(\.id), [goals[1].id, goals[2].id, goals[4].id])
        XCTAssertEqual(preview.exercises.map(\.sets), [1, 2, 2])
        XCTAssertEqual(preview.exercises.map(\.reps), [15, 6, 1])
        XCTAssertEqual(preview.exercises.map(\.kilograms), [nil, 45, nil])
        XCTAssertEqual(preview.exercises.map(\.unit), ["次", "次", "分钟"])
        XCTAssertEqual(log.plannedExercises, goals)
        let progress = TrainingReview(log: log, history: []).planProgress
        XCTAssertEqual(progress.planned - progress.recorded, preview.exercises.reduce(0) { $0 + $1.sets })
        let restored = try JSONDecoder().decode(WorkoutLog.self, from: JSONEncoder().encode(log))
        XCTAssertEqual(restored.unrecordedSession, preview)
    }

    func testRequiresUsableSnapshotAndNeverTreatsBelowTargetAsUnrecorded() throws {
        var log = WorkoutLog(date: .now, name: "上肢", sets: [], withinPlan: true)
        XCTAssertNil(log.unrecordedSession)
        log.plannedExercises = []
        XCTAssertNil(log.unrecordedSession)
        log.plannedExercises = [Exercise(name: " ", sets: 1)]
        XCTAssertNil(log.unrecordedSession)
        log.plannedExercises = [Exercise(name: "卧推", sets: 1, reps: 0)]
        XCTAssertNil(log.unrecordedSession)
        log.plannedExercises = [Exercise(name: "卧推", sets: 1, reps: 8, kilograms: 40)]
        log.sets = [SetRecord(exercise: "卧推", reps: 4, kilograms: nil)]
        XCTAssertNil(log.unrecordedSession)
        let reference = WorkoutLog(date: .now, name: "上肢 · 未记组", sets: [], withinPlan: false,
                                   plannedExercises: log.plannedExercises, referenceDate: log.date)
        XCTAssertEqual(reference.unrecordedSession?.name, reference.name)
        XCTAssertEqual(reference.unrecordedSession?.exercises, log.plannedExercises)
    }

    @MainActor
    func testStartsIndependentEmptyReferenceWithoutReplacingDraftOrAdvancingPlan() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appending(path: "state.json")
        let store = FitnessStore(stateURL: file)
        let leg = TrainingSession(name: "腿日", exercises: [Exercise(name: "腿举", sets: 3, reps: 8, kilograms: 40)])
        let plan = Plan(mode: .rotation, rotation: [leg, TrainingSession(name: "背日")],
                        rotationDays: Set(Weekday.allCases))
        XCTAssertTrue(store.savePlan(plan))
        let draft = try XCTUnwrap(store.openWorkout(leg, withinPlan: true))
        let set = SetRecord(exercise: "腿举", reps: 7, kilograms: 35)
        XCTAssertTrue(store.addSet(set, to: draft.id, exerciseIndex: 0))
        let log = try XCTUnwrap(store.finishWorkout(draft.id))
        XCTAssertTrue(log.withinPlan)
        XCTAssertEqual(store.plan.cursor, 1)
        let after = store.plan
        let preview = try XCTUnwrap(log.unrecordedSession)
        var altered = preview
        altered.exercises[0].sets += 1
        XCTAssertNil(store.startUnrecorded(log.id, expecting: altered))
        XCTAssertNil(store.startUnrecorded(UUID(), expecting: preview))
        let extra = try XCTUnwrap(store.startUnrecorded(log.id, expecting: preview))
        XCTAssertNotEqual(extra.id, log.id)
        XCTAssertFalse(extra.withinPlan)
        XCTAssertEqual(extra.referenceDate, log.date)
        XCTAssertEqual(extra.plannedExercises, preview.exercises)
        XCTAssertEqual(extra.session.exercises.map(\.sets), [2])
        XCTAssertTrue(extra.sets.isEmpty)
        XCTAssertNil(store.startUnrecorded(log.id, expecting: preview))
        XCTAssertNil(store.finishWorkout(extra.id))
        let reopened = FitnessStore(stateURL: file)
        XCTAssertEqual(reopened.data.workoutDraft, extra)
        XCTAssertTrue(reopened.addSet(SetRecord(exercise: "腿举", reps: 8, kilograms: 40),
                                      to: extra.id, exerciseIndex: 0))
        let saved = try XCTUnwrap(reopened.finishWorkout(extra.id))
        XCTAssertEqual(saved.sets.count, 1)
        XCTAssertFalse(saved.withinPlan)
        XCTAssertEqual(saved.unrecordedSession?.exercises.first?.sets, 1)
        XCTAssertEqual(reopened.data.logs.last, log)
        XCTAssertEqual(reopened.plan, after)
        reopened.removeWorkout(log.id)
        XCTAssertNil(reopened.startUnrecorded(log.id, expecting: preview))
    }

    @MainActor
    func testVideoOnlySnapshotIsRecheckedAfterCreditingAndCorrectingASet() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FitnessStore(stateURL: root.appending(path: "state.json"))
        let leg = TrainingSession(name: "腿日", exercises: [Exercise(name: "腿举", sets: 2, reps: 8, kilograms: 40)])
        let draft = try XCTUnwrap(store.openWorkout(leg, withinPlan: true))
        let file = root.appending(path: "training.mov")
        try Data([1]).write(to: file)
        XCTAssertTrue(store.saveClip(file: file, station: GymStation.legPress.rawValue, workoutID: draft.id))
        let clip = try XCTUnwrap(store.clips.first)
        let log = try XCTUnwrap(store.finishWorkout(draft.id))
        let initial = try XCTUnwrap(log.unrecordedSession)
        XCTAssertEqual(initial.exercises, leg.exercises)
        XCTAssertTrue(store.confirmRepetitions(8, for: clip.id))
        XCTAssertTrue(store.saveVideoSet(for: clip.id, count: 8, replacing: nil, kilograms: 35))
        XCTAssertNil(store.startUnrecorded(log.id, expecting: initial))
        let updated = try XCTUnwrap(store.data.logs.first?.unrecordedSession)
        XCTAssertEqual(updated.exercises.map(\.sets), [1])
        let first = try XCTUnwrap(store.data.logs.first?.sets.first)
        XCTAssertTrue(store.correctSet(first, in: log.id, amount: 8, kilograms: 40))
        let latest = try XCTUnwrap(store.data.logs.first?.unrecordedSession)
        XCTAssertEqual(updated.exercises, latest.exercises)
        XCTAssertNil(store.startUnrecorded(log.id, expecting: updated))
        XCTAssertNil(store.data.workoutDraft)
        XCTAssertNotNil(store.startUnrecorded(log.id, expecting: latest))
    }
}
