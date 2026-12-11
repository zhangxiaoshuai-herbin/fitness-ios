import XCTest
@testable import Fitness

final class WeeklyTrainingReviewTests: XCTestCase {
    func testWeeklyReviewCountsDaysAndSessionsSeparatelyAcrossNewYear() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 8 * 3600))
        func date(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
            try XCTUnwrap(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 16)))
        }
        func workout(_ date: Date, planned: Bool) -> WorkoutLog {
            WorkoutLog(date: date, name: planned ? "胸日" : "自由训练", sets: [], withinPlan: planned, capturedClips: 1)
        }
        let monday = try date(2026, 12, 28)
        let wednesday = try date(2026, 12, 30)
        let friday = try date(2027, 1, 1)
        let thursday = try date(2026, 12, 31)
        let previous = try date(2026, 12, 27)
        let today = try date(2027, 1, 2)
        var plan = Plan(fixed: [.monday: TrainingSession(name: "胸日"), .wednesday: TrainingSession(name: "腿日")])
        plan.moved[calendar.startOfDay(for: wednesday)] = calendar.startOfDay(for: friday)
        let logs = [workout(monday, planned: true), workout(monday, planned: false),
                    workout(thursday, planned: false), workout(previous, planned: false)]
        let week = WeeklyTrainingReview(week: today, today: today, logs: logs, plan: plan, calendar: calendar)
        XCTAssertEqual(week.days.first?.date, calendar.startOfDay(for: monday))
        XCTAssertEqual(week.trainingDays, 2)
        XCTAssertEqual(week.sessions, 3)
        XCTAssertEqual(week.plannedDays, 2)
        XCTAssertEqual(week.completedPlanDays, 1)
        XCTAssertNil(week.days[2].planned)
        XCTAssertEqual(week.days[4].planned, "腿日")
        let history = WeeklyTrainingReview(week: previous, today: today, logs: logs, plan: plan, calendar: calendar)
        XCTAssertFalse(history.includesSchedule)
        XCTAssertEqual(history.trainingDays, 1)
        XCTAssertEqual(history.plannedDays, 0)
    }

    func testRotationShowsCompletedSlotsAndExcludesTheDeferredDay() throws {
        let calendar = Calendar(identifier: .gregorian)
        let today = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 20)))
        let monday = WeeklyTrainingReview.monday(containing: today, calendar: calendar)
        let plan = Plan(mode: .rotation, rotation: [TrainingSession(name: "推训练")],
                        rotationDeferredDay: calendar.startOfDay(for: today))
        let logged = WorkoutLog(date: monday, name: "推训练", sets: [], withinPlan: true)
        let review = WeeklyTrainingReview(week: today, today: today, logs: [logged], plan: plan, calendar: calendar)
        XCTAssertEqual(review.plannedDays, 2)
        XCTAssertEqual(review.completedPlanDays, 1)
        XCTAssertEqual(review.days[0].planned, "推训练")
        XCTAssertEqual(review.days[2].planned, "轮转训练")
        XCTAssertNil(review.days[4].planned)
    }
}
