import XCTest
@testable import Fitness

final class SessionRecapTests: XCTestCase {
    func testSeparatesRecordedSpanFromTimedMovementsAndVolume() {
        let start = Date(timeIntervalSince1970: 1_750_000_000)
        let log = WorkoutLog(date: start, name: "混合", sets: [
            SetRecord(exercise: "腿举", reps: 8, kilograms: 25),
            SetRecord(exercise: "腿举", reps: 10, kilograms: nil),
            SetRecord(exercise: "骑车", reps: 12, kilograms: nil, timed: true, timeUnit: "分钟"),
            SetRecord(exercise: "平板", reps: 75, kilograms: nil, timed: true, timeUnit: "秒")
        ], withinPlan: false, finishedAt: start.addingTimeInterval(3978))
        let summary = SessionRecap(log)
        XCTAssertEqual(summary.duration, "1 小时 6 分")
        XCTAssertEqual(summary.timed, "13 分 15 秒")
        XCTAssertEqual(summary.withLoad, 1)
        XCTAssertEqual(log.weightedVolume, 200)
        XCTAssertEqual(log.repetitions, 18)
    }

    func testLegacyAndReversedClocksDoNotInventTime() {
        let start = Date.now
        var log = WorkoutLog(date: start, name: "录像", sets: [], withinPlan: false, capturedClips: 2)
        XCTAssertNil(SessionRecap(log).duration)
        XCTAssertNil(SessionRecap(log).timed)
        log.finishedAt = start.addingTimeInterval(-18)
        XCTAssertNil(SessionRecap(log).duration)
        log.finishedAt = start.addingTimeInterval(39)
        XCTAssertEqual(SessionRecap(log).duration, "不到 1 分钟")
    }

    func testCrossMidnightUsesElapsedSecondsAndNeverReportsDaysAsExercise() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let start = Date(timeIntervalSince1970: 86_400 - 60)
        var log = WorkoutLog(date: start, name: "夜练", sets: [], withinPlan: false,
                             finishedAt: start.addingTimeInterval(180))
        let summary = SessionRecap(log, calendar: calendar)
        XCTAssertTrue(summary.isOvernight)
        XCTAssertEqual(summary.duration, "3 分")
        log.finishedAt = start.addingTimeInterval(86_400)
        XCTAssertNil(SessionRecap(log, calendar: calendar).duration)
    }

    func testHistoryAndCurrentCorrectionsInvalidateSnapshot() async throws {
        let cache = SessionReviewCache()
        let set = SetRecord(exercise: "划船", reps: 9, kilograms: 20)
        var current = WorkoutLog(date: .now, name: "拉", sets: [set], withinPlan: true,
                                 plannedExercises: [Exercise(name: "划船", sets: 2, reps: 10)])
        var old = WorkoutLog(date: current.date.addingTimeInterval(-3000), name: "背", sets: [set], withinPlan: false)
        let first = await cache.snapshot(log: current, history: [current, old])
        XCTAssertEqual(first.remaining?.exercises.first?.sets, 1)
        XCTAssertEqual(first.review.rows.first?.prior?.amount, 9)
        old.sets[0] = SetRecord(exercise: "划船", reps: 8, kilograms: 20)
        let second = await cache.snapshot(log: current, history: [current, old])
        XCTAssertEqual(second.review.rows.first?.prior?.amount, 8)
        current.sets.append(SetRecord(exercise: "划船", reps: 11, kilograms: 20, videoClipID: UUID()))
        let third = await cache.snapshot(log: current, history: [current, old])
        XCTAssertEqual(third.sets.values.first?.count, 2)
        XCTAssertEqual(third.review.planProgress.met, 1)
        XCTAssertNil(third.remaining)
    }
}
