import XCTest
@testable import Fitness

final class TrainingReviewTests: XCTestCase {
    func testMovementTrendSeparatesMissingAndExplicitZeroWeight() throws {
        let date = Date.now.addingTimeInterval(-100)
        let entries = [
            SetRecord(exercise: "站姿提踵", reps: 12, kilograms: nil),
            SetRecord(exercise: "站姿提踵", reps: 10, kilograms: 0),
            SetRecord(exercise: "站姿提踵", reps: 30, kilograms: nil, timed: true, timeUnit: "秒")
        ]
        let first = WorkoutLog(date: date, name: "腿日", sets: entries, withinPlan: false)
        let second = WorkoutLog(date: date.addingTimeInterval(-100), name: "居家练习",
                                sets: [entries[0]], withinPlan: false)
        let third = WorkoutLog(date: date.addingTimeInterval(-200), name: "负重训练",
                               sets: [SetRecord(exercise: "提踵", reps: 15, kilograms: 25.5)],
                               withinPlan: false)
        let history = [second, third, first]
        let repetitions = TrainingReview.visits(for: "站姿提踵", unit: "次", before: .now, in: history)
        XCTAssertEqual(repetitions.map(\.totalAmount), [22, 12, 15])
        XCTAssertEqual(repetitions.map(\.maximumRecordedWeight), [0, nil, 25.5])
        let timed = try XCTUnwrap(TrainingReview.visits(for: "站姿提踵", unit: "秒", before: .now, in: history).first)
        XCTAssertEqual(timed.totalAmount, 30)
        XCTAssertNil(timed.maximumRecordedWeight)
    }

    @MainActor
    func testRepeatingAReportRestoresTheActualDosesAsUnrecordedReference() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let state = folder.appending(path: "state.json")
        let store = FitnessStore(stateURL: state)
        let workout = try XCTUnwrap(store.openWorkout(TrainingSession(name: "腿日"), withinPlan: false))
        let first = SetRecord(exercise: "腿举", reps: 8, kilograms: 35)
        let second = SetRecord(exercise: "腿举", reps: 10, kilograms: 45)
        let hold = SetRecord(exercise: "平板支撑", reps: 35, kilograms: nil, timed: true, timeUnit: "秒")
        XCTAssertTrue(store.addSet(first, to: workout.id, exerciseIndex: 0))
        XCTAssertTrue(store.addSet(SetRecord(exercise: first.exercise, reps: first.reps, kilograms: first.kilograms),
                                   to: workout.id, exerciseIndex: 0))
        XCTAssertTrue(store.addSet(second, to: workout.id, exerciseIndex: 0))
        XCTAssertTrue(store.addSet(hold, to: workout.id, exerciseIndex: 0))
        let source = try XCTUnwrap(store.finishWorkout(workout.id))
        let plan = store.plan

        let copy = try XCTUnwrap(store.repeatWorkout(source.id))
        XCTAssertNotEqual(copy.id, source.id)
        XCTAssertEqual(copy.referenceDate, source.date)
        XCTAssertFalse(copy.withinPlan)
        XCTAssertTrue(copy.sets.isEmpty)
        XCTAssertNil(store.repeatWorkout(source.id))
        XCTAssertNil(store.finishWorkout(copy.id))
        XCTAssertEqual(copy.session.exercises.map(\.sets), [2, 1, 1])
        XCTAssertEqual(copy.session.exercises.map(\.reps), [8, 10, 35])
        XCTAssertEqual(copy.session.exercises.map(\.unit), ["次", "次", "秒"])
        XCTAssertEqual(copy.session.exercises.map(\.kilograms), [35, 45, nil])
        XCTAssertEqual(copy.plannedExercises, copy.session.exercises)

        let restored = FitnessStore(stateURL: state)
        XCTAssertEqual(restored.data.workoutDraft, copy)
        XCTAssertTrue(restored.addSet(SetRecord(exercise: second.exercise, reps: second.reps, kilograms: second.kilograms),
                                      to: copy.id, exerciseIndex: 1))
        let log = try XCTUnwrap(restored.finishWorkout(copy.id))
        XCTAssertEqual(log.sets.count, 1)
        XCTAssertEqual(log.referenceDate, source.date)
        XCTAssertEqual(TrainingReview(log: log, history: restored.data.logs).planProgress.planned, 4)
        XCTAssertEqual(restored.data.logs.last, source)
        XCTAssertEqual(restored.plan, plan)
        XCTAssertFalse(log.withinPlan)
    }

    @MainActor
    func testVideoVerificationCanReplaceAnExistingSetOrAddExactlyOneSet() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let state = folder.appending(path: "state.json")
        let file = folder.appending(path: "recording.mov")
        let store = FitnessStore(stateURL: state)
        let goals = [Exercise(name: "腿举", sets: 2, reps: 8, kilograms: 40)]
        let workout = try XCTUnwrap(store.openWorkout(TrainingSession(name: "腿日", exercises: goals), withinPlan: true))
        let first = SetRecord(exercise: "腿举", reps: 6, kilograms: 40)
        let unrelated = SetRecord(exercise: "高位下拉", reps: 12, kilograms: 25)
        XCTAssertTrue(store.addSet(first, to: workout.id, exerciseIndex: 0))
        XCTAssertTrue(store.addSet(unrelated, to: workout.id, exerciseIndex: 0))

        func recordClip() throws -> TrainingClip {
            try Data([1]).write(to: file)
            XCTAssertTrue(store.saveClip(file: file, station: GymStation.legPress.rawValue, workoutID: workout.id))
            return try XCTUnwrap(store.clips.first)
        }
        let firstClip = try recordClip()
        XCTAssertFalse(firstClip.canAnalyze)
        XCTAssertEqual(store.videoSetContext(for: firstClip.id)?.records, [first])
        XCTAssertFalse(store.saveVideoSet(for: firstClip.id, count: 8, replacing: first, kilograms: nil))
        XCTAssertTrue(store.confirmRepetitions(8, for: firstClip.id))
        XCTAssertFalse(store.saveVideoSet(for: firstClip.id, count: 8, replacing: unrelated, kilograms: nil))
        XCTAssertTrue(store.saveVideoSet(for: firstClip.id, count: 8, replacing: first, kilograms: nil))
        XCTAssertFalse(store.saveVideoSet(for: firstClip.id, count: 8, replacing: nil, kilograms: 40))
        XCTAssertEqual(store.data.workoutDraft?.sets.count, 2)
        let attributed = try XCTUnwrap(store.videoSetContext(for: firstClip.id)?.linked)
        XCTAssertEqual(attributed.id, first.id)
        XCTAssertEqual(attributed.kilograms, 40)

        let secondClip = try recordClip()
        XCTAssertTrue(store.confirmRepetitions(9, for: secondClip.id))
        XCTAssertFalse(store.saveVideoSet(for: secondClip.id, count: 9, replacing: attributed, kilograms: nil))
        let log = try XCTUnwrap(store.finishWorkout(workout.id))
        XCTAssertTrue(store.addPost(text: "今天的训练", workout: log))
        XCTAssertTrue(store.saveVideoSet(for: secondClip.id, count: 9, replacing: nil, kilograms: 42.5))
        XCTAssertFalse(store.saveVideoSet(for: secondClip.id, count: 9, replacing: nil, kilograms: 42.5))
        XCTAssertTrue(store.confirmRepetitions(10, for: secondClip.id))
        let secondSet = try XCTUnwrap(store.videoSetContext(for: secondClip.id)?.linked)
        XCTAssertTrue(store.saveVideoSet(for: secondClip.id, count: 10, replacing: secondSet, kilograms: nil))
        XCTAssertFalse(store.saveVideoSet(for: secondClip.id, count: 10, replacing: secondSet, kilograms: nil))
        XCTAssertTrue(store.correctSet(attributed, in: log.id, amount: 8, kilograms: 45))

        let restarted = FitnessStore(stateURL: state)
        let updated = try XCTUnwrap(restarted.data.logs.first)
        XCTAssertEqual(updated.sets.count, 3)
        XCTAssertEqual(updated.sets[1], unrelated)
        XCTAssertEqual(updated.sets.map(\.videoClipID), [firstClip.id, nil, secondClip.id])
        XCTAssertEqual(updated.sets.map(\.reps), [8, 12, 10])
        XCTAssertEqual(updated.weightedVolume, 1085)
        XCTAssertEqual(TrainingReview(log: updated, history: []).planProgress.met, 2)
        XCTAssertEqual(restarted.data.posts.first?.workout, updated)
        restarted.removeClip(firstClip)
        XCTAssertEqual(restarted.data.logs.first?.sets.count, 3)
    }

    @MainActor
    func testCorrectionRefreshesReportHistoryAndLocalTrainingCard() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "state.json")
        let store = FitnessStore(stateURL: url)
        let goals = [Exercise(name: "腿举", sets: 1, reps: 8, kilograms: 40)]
        let draft = try XCTUnwrap(store.openWorkout(TrainingSession(name: "腿日", exercises: goals), withinPlan: true))
        let original = SetRecord(exercise: "腿举", reps: 6, kilograms: 30)
        let hold = SetRecord(exercise: "平板支撑", reps: 30, kilograms: nil, timed: true, timeUnit: "秒")
        XCTAssertTrue(store.addSet(original, to: draft.id, exerciseIndex: 0))
        XCTAssertTrue(store.addSet(hold, to: draft.id, exerciseIndex: 0))
        let log = try XCTUnwrap(store.finishWorkout(draft.id))
        XCTAssertTrue(store.addPost(text: "今天的训练", workout: log))
        XCTAssertEqual(TrainingReview(log: log, history: []).planProgress.met, 0)
        XCTAssertFalse(store.correctSet(original, in: log.id, amount: 0, kilograms: 42.5))
        XCTAssertFalse(store.correctSet(hold, in: log.id, amount: 35, kilograms: 12))
        XCTAssertTrue(store.correctSet(original, in: log.id, amount: 8, kilograms: 42.5))
        XCTAssertFalse(store.correctSet(original, in: log.id, amount: 9, kilograms: 50))
        XCTAssertTrue(store.correctSet(hold, in: log.id, amount: 45, kilograms: nil))
        let restored = FitnessStore(stateURL: url)
        let updated = try XCTUnwrap(restored.data.logs.first)
        XCTAssertEqual(updated.id, log.id)
        XCTAssertEqual(updated.finishedAt, log.finishedAt)
        XCTAssertEqual(updated.plannedExercises, goals)
        XCTAssertEqual(updated.sets.map(\.id), log.sets.map(\.id))
        XCTAssertEqual(updated.weightedVolume, 340)
        XCTAssertEqual(updated.activitySeconds, 45)
        XCTAssertEqual(TrainingReview(log: updated, history: restored.data.logs).planProgress.met, 1)
        XCTAssertEqual(restored.data.posts.first?.workout, updated)
        let visits = TrainingReview.visits(for: "腿举", unit: "次", before: .now.addingTimeInterval(30), in: restored.data.logs)
        XCTAssertEqual(visits.first?.sets.first?.kilograms, 42.5)
    }

    func testActionHistoryUsesFinishTimePreservesIndividualSetsAndMatchesUnit() {
        let now = Date()
        let first = SetRecord(exercise: "提踵", reps: 10, kilograms: nil)
        let second = SetRecord(exercise: "站姿提踵", reps: 7, kilograms: 32.5)
        let timed = SetRecord(exercise: "提踵", reps: 30, kilograms: nil, timed: true, timeUnit: "秒")
        func log(_ start: Double, _ finish: Double?, _ sets: [SetRecord]) -> WorkoutLog {
            WorkoutLog(date: now.addingTimeInterval(start), name: "腿日", sets: sets,
                       withinPlan: true, finishedAt: finish.map { now.addingTimeInterval($0) })
        }
        let old = log(-500, nil, [first, timed])
        let latest = log(-800, -30, [first, second])
        let history = [old, log(-80, 20, [first]), log(-80, -10, [timed]), latest]
        let visits = TrainingReview.visits(for: "站姿提踵 ", unit: "次", before: now, in: history)
        XCTAssertEqual(visits.map(\.id), [latest.id, old.id])
        XCTAssertEqual(visits.map(\.sets), [[first, second], [first]])
        XCTAssertTrue(TrainingReview.visits(for: "提踵", unit: "分钟", before: now, in: history).isEmpty)
    }

    @MainActor
    func testPlanSurvivesMidWorkoutChangesAndDoesNotTreatExtraExerciseAsPlanned() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let path = root.appending(path: "state.json")
        let store = FitnessStore(stateURL: path)
        let targets = [Exercise(name: "哑铃卧推", sets: 3, reps: 8, kilograms: 12),
                       Exercise(name: "平板支撑", sets: 2, reps: 25, timed: true, timeUnit: "秒")]
        let draft = try XCTUnwrap(store.openWorkout(TrainingSession(name: "周计划", exercises: targets), withinPlan: true))
        let extra = try XCTUnwrap(LibraryMovement.all.first { $0.name == "徒手深蹲" })
        XCTAssertNotNil(store.selectMovement(extra, in: draft.id))
        XCTAssertTrue(store.addSet(SetRecord(exercise: extra.name, reps: 10, kilograms: nil), to: draft.id, exerciseIndex: 2))
        let restored = FitnessStore(stateURL: path)
        let log = try XCTUnwrap(restored.finishWorkout(draft.id))
        let review = TrainingReview(log: log, history: restored.data.logs)
        XCTAssertEqual(log.plannedExercises, targets)
        XCTAssertEqual(review.rows.map(\.actual.amount), [0, 0, 10])
        XCTAssertEqual(review.rows[1].target?.amount, 50)
        XCTAssertNil(review.rows[2].target)
        XCTAssertEqual(review.next, "哑铃卧推原定 3 组，共 24 次 · 12 kg，本次没有记组。")
    }

    func testPreviousComparableSessionExcludesLaterRecordsAndKeepsLoadRangeAndUnits() throws {
        let now = Date()
        let first = SetRecord(exercise: "提踵", reps: 10, kilograms: 5)
        let second = SetRecord(exercise: "站姿提踵", reps: 8, kilograms: 8)
        let timed = SetRecord(exercise: "站姿提踵", reps: 20, kilograms: nil, timed: true, timeUnit: "秒")
        func log(_ offset: Double, _ sets: [SetRecord]) -> WorkoutLog {
            WorkoutLog(date: now.addingTimeInterval(offset), name: "训练", sets: sets, withinPlan: false)
        }
        let target = log(0, [second, timed])
        let history = [log(20, [second]), log(-20, [first, second]), log(-10, [timed]), target]
        let report = TrainingReview(log: target, history: history)
        XCTAssertEqual(report.rows[0].prior?.amount, 18)
        XCTAssertEqual(report.rows[0].prior?.loads, Set([5.0, 8.0]))
        XCTAssertEqual(report.rows[1].prior?.amount, 20)
        XCTAssertNil(report.rows[0].target)
        XCTAssertTrue(TrainingReview(log: log(0, []), history: history).rows.isEmpty)
    }

    func testPlanCompletionUsesIndividualSetsWeightAndDuration() throws {
        let planned = [
            Exercise(name: "腿举", sets: 3, reps: 8, kilograms: 40),
            Exercise(name: "平板支撑", sets: 2, reps: 30, timed: true, timeUnit: "秒"),
            Exercise(name: "哑铃卧推", sets: 1, reps: 6, kilograms: 20),
            Exercise(name: "哑铃卧推", sets: 1, reps: 10, kilograms: 15)
        ]
        let records = [
            SetRecord(exercise: "腿举", reps: 6, kilograms: 40),
            SetRecord(exercise: "腿举", reps: 8, kilograms: nil),
            SetRecord(exercise: "腿举", reps: 10, kilograms: 45),
            SetRecord(exercise: "腿举", reps: 15, kilograms: 50),
            SetRecord(exercise: "平板支撑", reps: 20, kilograms: nil, timed: true, timeUnit: "秒"),
            SetRecord(exercise: "平板支撑", reps: 40, kilograms: nil, timed: true, timeUnit: "秒"),
            SetRecord(exercise: "哑铃卧推", reps: 6, kilograms: 20),
            SetRecord(exercise: "哑铃卧推", reps: 10, kilograms: 12),
            SetRecord(exercise: "徒手深蹲", reps: 8, kilograms: nil)
        ]
        let log = WorkoutLog(date: .now, name: "完整计划", sets: records, withinPlan: true, plannedExercises: planned)
        let report = TrainingReview(log: log, history: [])
        XCTAssertEqual(report.planProgress.planned, 7)
        XCTAssertEqual(report.planProgress.recorded, 7)
        XCTAssertEqual(report.planProgress.met, 3)
        XCTAssertEqual(report.planProgress.missingWeight, 1)
        XCTAssertEqual(report.rows.map(\.progress?.met), [1, 1, 1, nil])
        XCTAssertEqual(report.rows[0].actual.sets, 4)
        XCTAssertEqual(report.rows[1].actual.amount, 60)
        XCTAssertTrue(try XCTUnwrap(report.next).contains("未填目标要求的重量"))
    }
}
