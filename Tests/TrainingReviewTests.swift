import XCTest
@testable import Fitness

final class TrainingReviewTests: XCTestCase {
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
}
