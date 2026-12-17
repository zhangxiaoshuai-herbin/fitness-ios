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
        XCTAssertTrue(firstClip.canAnalyze)
        XCTAssertEqual(firstClip.recordedExerciseName, "腿举")
        XCTAssertNil(firstClip.pendingAnalysis)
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
        let automatic = MotionReview(start: 0, end: 5, completions: [4.6], visibleSamples: 40,
                                     samples: 40, interrupted: false)
        XCTAssertTrue(store.saveReview(automatic, for: firstClip.id))
        let checked = try XCTUnwrap(store.clips.first(where: { $0.id == firstClip.id }))
        XCTAssertEqual(checked.confirmedRepetitions, 8)
        XCTAssertNil(checked.suggestedCount)
        XCTAssertEqual(store.videoSetContext(for: firstClip.id)?.linked, attributed)

        let secondClip = try recordClip()
        XCTAssertTrue(store.saveReview(automatic, for: secondClip.id))
        XCTAssertFalse(store.saveVideoSet(for: secondClip.id, count: 1, replacing: nil, kilograms: 42.5))
        XCTAssertEqual(store.data.workoutDraft?.sets.count, 2)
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
        // An editor opened before another edit may not append or unlink stale information.
        let snapshot = try XCTUnwrap(restarted.videoSetContext(for: secondClip.id))
        XCTAssertFalse(restarted.unlinkZeroCountSet(in: snapshot))
        XCTAssertTrue(restarted.confirmRepetitions(0, for: secondClip.id))
        XCTAssertTrue(restarted.correctSet(updated.sets[2], in: log.id, amount: 10, kilograms: 50))
        XCTAssertFalse(restarted.unlinkZeroCountSet(in: snapshot))
        let current = try XCTUnwrap(restarted.videoSetContext(for: secondClip.id))
        XCTAssertTrue(restarted.unlinkZeroCountSet(in: current))
        XCTAssertFalse(restarted.unlinkZeroCountSet(in: current))
        let reopened = FitnessStore(stateURL: state)
        let preserved = try XCTUnwrap(reopened.data.logs.first)
        XCTAssertEqual(preserved.sets.map(\.videoClipID), [firstClip.id, nil, nil])
        XCTAssertEqual(preserved.sets.map(\.reps), [8, 12, 10])
        XCTAssertEqual(preserved.sets[2].kilograms, 50)
        XCTAssertEqual(preserved.sets[2].id, updated.sets[2].id)
        XCTAssertEqual(reopened.data.posts.first?.workout, preserved)
        XCTAssertEqual(reopened.videoReport(for: log.id).items.first?.accounting, .zero)
        XCTAssertTrue(reopened.confirmRepetitions(9, for: secondClip.id))
        XCTAssertFalse(reopened.saveVideoSet(for: secondClip.id, count: 9, replacing: nil, kilograms: nil,
                                              expecting: snapshot))
        XCTAssertEqual(reopened.data.logs.first?.sets.count, 3)
        reopened.removeClip(firstClip)
        XCTAssertEqual(reopened.data.logs.first?.sets.count, 3)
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

    func testReviewNormalizesNamesAndChoosesLatestFinishPerMovementWithoutSortingHistory() throws {
        let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
        func record(_ name: String, _ reps: Int) -> SetRecord {
            SetRecord(exercise: name, reps: reps, kilograms: 25)
        }
        func log(_ start: Double, _ end: Double?, _ sets: [SetRecord]) -> WorkoutLog {
            WorkoutLog(date: now.addingTimeInterval(start), name: "训练", sets: sets, withinPlan: false,
                       finishedAt: end.map { now.addingTimeInterval($0) })
        }
        var current = log(-20, 0, [record(" ＳＱＵＡＴ ", 10), record("s quat", 8), record(" 提踵 ", 12)])
        current.plannedExercises = [Exercise(name: "Squat", sets: 2, reps: 8, kilograms: 25)]
        let old = log(-150, nil, [record("Squat", 7), record("站姿提踵", 10)])
        let latest = log(-90000, -40, [record("squat", 8), record("Squat", 8)])
        let middle = log(-91, -65, [record("站姿提踵", 11), record("squat", 8)])
        let future = log(-200, 2, [record("squat", 99)])
        let review = TrainingReview(log: current, history: [old, latest, current, middle, future])
        XCTAssertEqual(review.rows.map(\.id.name), ["Squat", "站姿提踵"])
        XCTAssertEqual(review.planProgress.met, 2)
        XCTAssertEqual(review.rows[0].priorDate, latest.finishedAt)
        XCTAssertEqual(review.rows[0].prior?.amount, 16)
        XCTAssertEqual(review.rows[0].comparison, "同为 2 组 · 比上次多 2 次")
        XCTAssertEqual(review.rows[1].priorDate, middle.finishedAt)
        XCTAssertEqual(review.rows[1].comparison, "同为 1 组 · 比上次多 1 次")
    }

    func testLongHistoryKeepsRareActionsAndUsesFreshValuesAfterCorrections() throws {
        let end = Date(timeIntervalSinceReferenceDate: 800_000_000)
        func log(_ seconds: Int, _ sets: [SetRecord]) -> WorkoutLog {
            WorkoutLog(date: end.addingTimeInterval(Double(seconds)), name: "训练", sets: sets, withinPlan: true)
        }
        let current = WorkoutLog(date: end, name: "训练", sets: [
            SetRecord(exercise: "提踵", reps: 10, kilograms: 0),
            SetRecord(exercise: "提踵", reps: 20, kilograms: nil, timed: true, timeUnit: "秒")
        ], withinPlan: true, plannedExercises: [Exercise(name: "首次训练")])
        let common = SetRecord(exercise: "卧推", reps: 8, kilograms: 30)
        let unrelated = (1...1_000).map { log(-$0, Array(repeating: common, count: 4)) }
        let earliest = log(-3_000, [SetRecord(exercise: "站姿提踵", reps: 7, kilograms: 10)])
        var rare = log(-2_000, [
            SetRecord(exercise: " 提踵 ", reps: 8, kilograms: 0),
            SetRecord(exercise: " 提踵 ", reps: 24, kilograms: nil, timed: true, timeUnit: "秒"),
            SetRecord(exercise: " 提踵 ", reps: 1, kilograms: nil, timed: true, timeUnit: "分钟")
        ])
        let future = log(1, current.sets)
        func review() -> TrainingReview {
            TrainingReview(log: current, history: unrelated + [future, earliest, rare, current])
        }
        let before = review()
        XCTAssertNil(before.rows[0].prior)
        XCTAssertEqual(before.rows[1].priorDate, rare.date)
        XCTAssertEqual(before.rows[1].prior?.loads, Set([0.0]))
        XCTAssertEqual(before.rows[1].prior?.amount, 8)
        XCTAssertEqual(before.rows[2].prior?.amount, 24)
        rare.sets[0] = SetRecord(exercise: " 提踵 ", reps: 11, kilograms: nil)
        let after = review()
        let changed = try XCTUnwrap(after.rows[1].prior)
        XCTAssertTrue(changed.loads.isEmpty)
        XCTAssertTrue(changed.hasUnknownLoad)
        XCTAssertEqual(changed.amount, 11)
        XCTAssertEqual(after.rows[2].prior?.amount, 24)
        let visits = TrainingReview.visits(for: "站姿提踵", unit: "次", before: end,
                                           in: unrelated + [future, earliest, rare, current])
        XCTAssertEqual(visits.map(\.totalAmount), [11, 7])
        XCTAssertEqual(visits.map(\.maximumRecordedWeight), [nil, 10])
    }

    func testComparisonSeparatesSetChangesUnknownWeightsAndMixedLoads() {
        let now = Date.now
        func comparison(_ current: [Double?], _ previous: [Double?]) -> String? {
            func log(_ loads: [Double?], _ reps: Int, _ date: Date) -> WorkoutLog {
                let sets = loads.map { SetRecord(exercise: "腿举", reps: reps, kilograms: $0) }
                return WorkoutLog(date: date, name: "腿日", sets: sets, withinPlan: false)
            }
            return TrainingReview(log: log(current, 8, now),
                                  history: [log(previous, 9, now.addingTimeInterval(-300))]).rows.first?.comparison
        }
        XCTAssertNil(comparison([30], []))
        XCTAssertEqual(comparison([30, 35], [40]), "比上次多记了 1 组")
        XCTAssertEqual(comparison([20], [20, 20, 20]), "比上次少记了 2 组")
        XCTAssertEqual(comparison([nil], [nil]), "同为 1 组 · 比上次少 1 次 · 两次都未填重量")
        XCTAssertEqual(comparison([0], [0]), "同为 1 组 · 比上次少 1 次")
        XCTAssertEqual(comparison([nil], [0]), "同为 1 组 · 重量记录不全，暂不比较次数")
        XCTAssertEqual(comparison([35, nil], [35, 35]), "同为 2 组 · 重量记录不全，暂不比较次数")
        XCTAssertEqual(comparison([25], [35]), "同为 1 组 · 两次负重不同，暂不比较次数")
        XCTAssertEqual(comparison([25, 35, 35], [25, 25, 35]), "同为 3 组 · 有不同重量的组，建议逐组对照")
    }

    func testComparisonKeepsSecondsMinutesAndUnrecordedActionsSeparate() {
        let now = Date.now
        func timed(_ amount: Int, _ unit: String) -> SetRecord {
            SetRecord(exercise: "平板支撑", reps: amount, kilograms: nil, timed: true, timeUnit: unit)
        }
        let previous = WorkoutLog(date: now.addingTimeInterval(-1000), name: "核心", sets: [
            timed(1, "分钟"), timed(33, "秒"), SetRecord(exercise: "卷腹", reps: 8, kilograms: nil)
        ], withinPlan: true)
        let current = WorkoutLog(date: now, name: "核心", sets: [timed(30, "秒"), timed(1, "分钟")],
                                 withinPlan: true, plannedExercises: [Exercise(name: "卷腹")])
        let review = TrainingReview(log: current, history: [previous])
        XCTAssertEqual(review.rows.map(\.id.unit), ["次", "秒", "分钟"])
        XCTAssertNil(review.rows[0].comparison)
        XCTAssertEqual(review.rows[1].comparison, "同为 1 组 · 比上次少 3 秒")
        XCTAssertEqual(review.rows[2].comparison, "同为 1 组 · 与上次一样，共 1 分钟")
    }

    func testEveryPlannedSetHasExactlyOneOutcomeAndNextPointsAtTheSet() throws {
        let goals = [Exercise(name: "腿举", sets: 5, reps: 8, kilograms: 40)]
        let records = [
            SetRecord(exercise: "腿举", reps: 8, kilograms: 40),
            SetRecord(exercise: "腿举", reps: 5, kilograms: nil),
            SetRecord(exercise: "腿举", reps: 8, kilograms: 30),
            SetRecord(exercise: "腿举", reps: 8, kilograms: nil),
            SetRecord(exercise: "其他动作", reps: 20, kilograms: 40)
        ]
        func report(_ sets: [SetRecord]) -> TrainingReview {
            TrainingReview(log: WorkoutLog(date: .now, name: "腿日", sets: sets, withinPlan: true,
                                           plannedExercises: goals), history: [])
        }
        let review = report(records)
        let p = review.planProgress
        XCTAssertEqual([p.met, p.belowTarget, p.missingWeight, p.unrecorded], [1, 2, 1, 1])
        XCTAssertEqual(p.met + p.belowTarget + p.missingWeight + p.unrecorded, p.planned)
        XCTAssertTrue(try XCTUnwrap(review.next).contains("第 4 组未填"))
        XCTAssertTrue(try XCTUnwrap(report([records[0], records[1]]).next).contains("第 2 组记录了 5 次"))
        XCTAssertTrue(try XCTUnwrap(report([records[0], records[2]]).next).contains("第 2 组记录了 30 kg"))
        XCTAssertTrue(try XCTUnwrap(report([records[0]]).next).contains("还有 4 组没记"))
        XCTAssertEqual(report([]).planProgress.unrecorded, 5)
        XCTAssertEqual(report([]).planProgress.label, "5 组没记")
        XCTAssertEqual(p.label, "1 组达标 · 2 组低于目标 · 1 组未填重量 · 1 组没记")
        XCTAssertEqual(report([records[3]]).rows.first?.progress?.label, "1 组未填重量 · 4 组没记")
    }
}
