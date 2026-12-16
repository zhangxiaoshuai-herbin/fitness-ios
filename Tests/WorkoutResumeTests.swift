import XCTest
@testable import Fitness

final class WorkoutResumeTests: XCTestCase {
    private var session: TrainingSession {
        TrainingSession(name: "全身力量", exercises: [
            Exercise(name: "深蹲"), Exercise(name: "卧推"), Exercise(name: "平板支撑", timed: true, timeUnit: "秒")
        ])
    }

    private func nextDay(after draft: WorkoutDraft) throws -> Date {
        try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 1, to: draft.startedAt))
    }

    @MainActor
    func testMoveEmptyWorkoutKeepsExerciseAndAdvancesMatchingRotationOnlyAtFinish() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appending(path: "state.json")
        let store = FitnessStore(stateURL: file)
        let original = session
        let plan = Plan(mode: .rotation, rotation: [original, TrainingSession(name: "轻松活动")],
                        rotationDays: Set(Weekday.allCases))
        XCTAssertTrue(store.savePlan(plan))
        let draft = try XCTUnwrap(store.openWorkout(original, withinPlan: true))
        let next = try nextDay(after: draft)
        XCTAssertFalse(store.canMoveEmptyWorkoutToToday(draft.id, now: draft.startedAt))
        XCTAssertNil(store.moveEmptyWorkoutToToday(UUID(), now: next))
        let extra = LibraryMovement(name: "自选肩推", area: "肩部", gear: "哑铃", aliases: "", cue: "", unit: "次")
        XCTAssertEqual(store.selectMovement(extra, in: draft.id), 3)
        let moved = try XCTUnwrap(store.moveEmptyWorkoutToToday(draft.id, now: next))
        XCTAssertEqual(moved.startedAt, next)
        XCTAssertTrue(moved.withinPlan)
        XCTAssertEqual(moved.exerciseIndex, 3)
        XCTAssertEqual(moved.session.exercises.last?.name, extra.name)
        XCTAssertEqual(moved.plannedExercises, original.exercises)
        XCTAssertNil(store.moveEmptyWorkoutToToday(draft.id, now: next))
        let reopened = FitnessStore(stateURL: file)
        XCTAssertEqual(reopened.data.workoutDraft, moved)
        XCTAssertEqual(reopened.plan.cursor, 0)
        XCTAssertTrue(reopened.data.logs.isEmpty)
        XCTAssertNotNil(reopened.data.weeklySchedules?[WeeklySchedule.key(for: next)])
        XCTAssertTrue(reopened.addSet(SetRecord(exercise: extra.name, reps: 8, kilograms: 10),
                                       to: moved.id, exerciseIndex: 3, now: next))
        let log = try XCTUnwrap(reopened.finishWorkout(moved.id, now: next.addingTimeInterval(60)))
        XCTAssertTrue(log.withinPlan)
        XCTAssertEqual(log.date, next)
        XCTAssertEqual(reopened.plan.cursor, 1)
    }

    @MainActor
    func testUnrelatedPlanAndRepeatKeepTargetsWithoutConsumingTodaysRotation() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FitnessStore(stateURL: root.appending(path: "state.json"))
        let original = session
        XCTAssertTrue(store.savePlan(Plan(fixed: [Weekday.on(.now): original])))
        let draft = try XCTUnwrap(store.openWorkout(original, withinPlan: true))
        let next = try nextDay(after: draft)
        let replacement = Plan(mode: .rotation, rotation: [session, TrainingSession(name: "轻松活动")],
                               rotationDays: Set(Weekday.allCases))
        XCTAssertTrue(store.savePlan(replacement, on: next))
        let moved = try XCTUnwrap(store.moveEmptyWorkoutToToday(draft.id, now: next))
        XCTAssertFalse(moved.withinPlan, "名称相同的新课不属于原计划")
        XCTAssertEqual(moved.plannedExercises, original.exercises)
        XCTAssertTrue(store.addSet(SetRecord(exercise: "深蹲", reps: 6, kilograms: 35),
                                    to: moved.id, exerciseIndex: 0, now: next))
        let log = try XCTUnwrap(store.finishWorkout(moved.id, now: next.addingTimeInterval(60)))
        XCTAssertFalse(log.withinPlan)
        XCTAssertEqual(store.plan.cursor, 0)
        let repeatDraft = try XCTUnwrap(store.repeatWorkout(log.id))
        let repeated = try XCTUnwrap(store.moveEmptyWorkoutToToday(repeatDraft.id, now: try nextDay(after: repeatDraft)))
        XCTAssertFalse(repeated.withinPlan)
        XCTAssertEqual(repeated.referenceDate, log.date)
        XCTAssertEqual(repeated.plannedExercises, repeatDraft.plannedExercises)
        XCTAssertEqual(repeated.session, repeatDraft.session)
    }

    @MainActor
    func testMidnightDoesNotReassignSetsPendingOrSavedRecordings() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appending(path: "state.json")
        let store = FitnessStore(stateURL: file)
        let draft = try XCTUnwrap(store.openWorkout(session, withinPlan: false))
        let next = try nextDay(after: draft)
        XCTAssertTrue(store.canMoveEmptyWorkoutToToday(draft.id, now: next))
        XCTAssertTrue(store.addSet(SetRecord(exercise: "深蹲", reps: 6, kilograms: 35), to: draft.id, exerciseIndex: 0))
        XCTAssertNil(store.moveEmptyWorkoutToToday(draft.id, now: next))
        XCTAssertTrue(store.undoSet(in: draft.id))
        let movie = try XCTUnwrap(store.reservePhoneClip(station: GymStation.rack.rawValue, workoutID: draft.id))
        let source = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "phone-interrupted", withExtension: "mov"))
        try FileManager.default.copyItem(at: source, to: movie)
        XCTAssertNil(store.moveEmptyWorkoutToToday(draft.id, now: next))
        let reopened = FitnessStore(stateURL: file)
        await reopened.recoverPendingPhoneClips()
        XCTAssertEqual(reopened.clips.count, 1)
        XCTAssertNil(reopened.moveEmptyWorkoutToToday(draft.id, now: next))
        let log = try XCTUnwrap(reopened.finishWorkout(draft.id, now: next))
        XCTAssertEqual(log.date, draft.startedAt)
        XCTAssertEqual(log.finishedAt, next)
    }

    @MainActor
    func testSwitchingBeforeRecordingRestoresTheExerciseWithoutAddingASet() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appending(path: "state.json")
        let store = FitnessStore(stateURL: file)
        let draft = try XCTUnwrap(store.openWorkout(session, withinPlan: false))
        XCTAssertTrue(store.selectWorkoutExercise(at: 1, in: draft.id))
        XCTAssertNil(store.finishWorkout(draft.id))
        let firstResume = FitnessStore(stateURL: file)
        XCTAssertEqual(firstResume.data.workoutDraft?.exerciseIndex, 1)
        XCTAssertEqual(firstResume.data.workoutDraft?.sets.count, 0)
        XCTAssertTrue(firstResume.data.logs.isEmpty)

        let record = SetRecord(exercise: "卧推", reps: 8, kilograms: 25)
        XCTAssertTrue(firstResume.addSet(record, to: draft.id, exerciseIndex: 1))
        let rest = try XCTUnwrap(firstResume.data.workoutDraft?.restEndsAt)
        XCTAssertTrue(firstResume.selectWorkoutExercise(at: 2, in: draft.id))
        XCTAssertFalse(firstResume.selectWorkoutExercise(at: -1, in: draft.id))
        XCTAssertFalse(firstResume.selectWorkoutExercise(at: 3, in: draft.id))
        let reopened = FitnessStore(stateURL: file)
        let active = try XCTUnwrap(reopened.data.workoutDraft)
        XCTAssertEqual(active.exerciseIndex, 2)
        XCTAssertEqual(active.diaryProgress, "平板支撑 · 已记 0 组")
        XCTAssertEqual(active.restEndsAt, rest)
        XCTAssertEqual(active.sets, [record])
        XCTAssertEqual(reopened.finishWorkout(draft.id)?.sets, [record])
        let next = try XCTUnwrap(reopened.openWorkout(session, withinPlan: false))
        XCTAssertFalse(reopened.selectWorkoutExercise(at: 1, in: draft.id))
        XCTAssertEqual(reopened.data.workoutDraft, next)
    }

    @MainActor
    func testPendingRecordingCanRecoverWithoutLosingCurrentExerciseOrCreatingEmptyLog() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appending(path: "state.json")
        let store = FitnessStore(stateURL: file)
        let draft = try XCTUnwrap(store.openWorkout(session, withinPlan: false))
        let movie = try XCTUnwrap(store.reservePhoneClip(station: GymStation.rack.rawValue, workoutID: draft.id))
        let source = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "phone-interrupted", withExtension: "mov"))
        try FileManager.default.copyItem(at: source, to: movie)

        let reopened = FitnessStore(stateURL: file)
        XCTAssertEqual(reopened.pendingPhoneClips(for: draft.id).count, 1)
        XCTAssertNil(reopened.finishWorkout(draft.id))
        XCTAssertTrue(reopened.data.logs.isEmpty)
        XCTAssertTrue(reopened.selectWorkoutExercise(at: 1, in: draft.id))
        await reopened.recoverPendingPhoneClips()

        let restored = FitnessStore(stateURL: file)
        XCTAssertTrue(restored.pendingPhoneClips(for: draft.id).isEmpty)
        XCTAssertEqual(restored.clips.map(\.workoutID), [draft.id])
        XCTAssertEqual(restored.data.workoutDraft?.exerciseIndex, 1)
        let log = try XCTUnwrap(restored.finishWorkout(draft.id))
        XCTAssertTrue(log.sets.isEmpty)
        XCTAssertEqual(log.capturedClips, 1)
    }
}
