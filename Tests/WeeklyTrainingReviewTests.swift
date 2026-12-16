import XCTest
@testable import Fitness

final class WeeklyTrainingReviewTests: XCTestCase {
    @MainActor
    func testAPlanEditPreservesPastDaysAndArchivesSurviveRelaunch() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "training-state.json")
        let calendar = Calendar.current
        let monday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 10)))
        let friday = try XCTUnwrap(calendar.date(byAdding: .day, value: 4, to: monday))
        let nextWeek = try XCTUnwrap(calendar.date(byAdding: .day, value: 7, to: monday))
        let original = Plan(fixed: [.monday: TrainingSession(name: "胸日"), .friday: TrainingSession(name: "腿日")])
        let revised = Plan(fixed: [.monday: TrainingSession(name: "上肢"), .friday: TrainingSession(name: "背日")])
        let store = FitnessStore(stateURL: file)
        XCTAssertTrue(store.savePlan(original, on: monday))
        XCTAssertTrue(store.savePlan(revised, on: friday))
        store.archiveCurrentWeek(on: nextWeek)
        let restored = FitnessStore(stateURL: file)
        let archived = try XCTUnwrap(restored.data.weeklySchedules?[WeeklySchedule.key(for: monday)])
        let review = WeeklyTrainingReview(week: monday, today: nextWeek, logs: restored.data.logs,
                                          plan: restored.plan, schedule: archived)
        XCTAssertEqual(review.plannedDays, 2)
        XCTAssertEqual(review.days[0].planned, "胸日")
        XCTAssertEqual(review.days[4].planned, "背日")
        XCTAssertEqual(review.completedPlanDays, 0)
        XCTAssertEqual(restored.data.weeklySchedules?.count, 2)
    }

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

    func testMissedRotationReprojectsOnlyUnfinishedDaysOfCurrentWeek() throws {
        let calendar = Calendar(identifier: .gregorian)
        let monday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 9)))
        let wednesday = try XCTUnwrap(calendar.date(byAdding: .day, value: 2, to: monday))
        let nextMonday = try XCTUnwrap(calendar.date(byAdding: .day, value: 7, to: monday))
        var plan = Plan(mode: .rotation, rotation: [TrainingSession(name: "推"), TrainingSession(name: "拉"),
                                                    TrainingSession(name: "腿")])
        let archive = try XCTUnwrap(WeeklySchedule.recording(plan, on: monday, completedToday: nil,
                                                             previous: nil, calendar: calendar))
        let free = WorkoutLog(date: monday, name: "散步", sets: [], withinPlan: false)
        let missed = WeeklyTrainingReview(week: monday, today: wednesday, logs: [free], plan: plan,
                                           schedule: archive, calendar: calendar)
        XCTAssertEqual(missed.days[0].planned, "推")
        XCTAssertEqual(missed.days[2].planned, "推")
        XCTAssertEqual(missed.days[4].planned, "拉")
        XCTAssertEqual(missed.plannedDays, 3)
        XCTAssertEqual(missed.completedPlanDays, 0)

        var deferred = plan
        XCTAssertNotNil(deferred.postpone(from: wednesday, calendar: calendar))
        let postponed = WeeklyTrainingReview(week: monday, today: wednesday, logs: [free], plan: deferred,
                                              schedule: archive, calendar: calendar)
        XCTAssertNil(postponed.days[2].planned)
        XCTAssertEqual(postponed.days[4].planned, "推")
        XCTAssertEqual(postponed.plannedDays, 2)

        plan.advance(on: wednesday, calendar: calendar)
        let completed = WorkoutLog(date: wednesday, name: "推", sets: [], withinPlan: true)
        let done = WeeklyTrainingReview(week: monday, today: wednesday, logs: [free, completed], plan: plan,
                                         schedule: archive, calendar: calendar)
        XCTAssertEqual(done.days[2].planned, "推")
        XCTAssertEqual(done.days[4].planned, "拉")
        XCTAssertEqual(done.completedPlanDays, 1)
        let historical = WeeklyTrainingReview(week: monday, today: nextMonday, logs: [free], plan: plan,
                                               schedule: archive, calendar: calendar)
        XCTAssertEqual(historical.days.map(\.planned), archive.titles)
        XCTAssertEqual(historical.days[2].planned, "拉")
        XCTAssertEqual(historical.days[4].planned, "腿")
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
