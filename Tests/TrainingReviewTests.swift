import XCTest
@testable import Fitness

final class TrainingReviewTests: XCTestCase {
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
        XCTAssertTrue(review.next?.contains("没有手动记组") == true)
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
