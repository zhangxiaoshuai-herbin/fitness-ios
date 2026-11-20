import XCTest
@testable import Fitness

final class PlannerTests: XCTestCase {
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        return value
    }

    private func date(_ day: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: 13))!
    }

    func testBeginnerCanGetTwoShortTrainingDays() throws {
        var athlete = Athlete()
        athlete.minutes = 20
        let plan = Plan.suggested(profile: athlete, days: [.monday, .thursday])
        XCTAssertEqual(Set(plan.fixed.keys), [.monday, .thursday])
        let workout = try XCTUnwrap(plan.session(on: date(23), today: date(23), calendar: calendar))
        XCTAssertEqual(workout.name, "全身训练")
        XCTAssertEqual(workout.exercises.count, 3)
        XCTAssertTrue(workout.exercises.allSatisfy { $0.sets == 2 })
        XCTAssertNil(plan.session(on: date(24), today: date(23), calendar: calendar))
    }

    func testFixedPostponementRetainsSessionAndDoesNotMoveTheWholeWeek() {
        let chest = TrainingSession(name: "胸日")
        let legs = TrainingSession(name: "腿日")
        var plan = Plan(fixed: [.monday: chest, .tuesday: legs])
        let next = plan.postpone(from: date(23), calendar: calendar)
        XCTAssertEqual(next, calendar.startOfDay(for: date(25)))
        XCTAssertNil(plan.session(on: date(23), today: date(23), calendar: calendar))
        XCTAssertEqual(plan.session(on: date(24), today: date(23), calendar: calendar), legs)
        XCTAssertEqual(plan.session(on: date(25), today: date(23), calendar: calendar), chest)
        XCTAssertEqual(plan.session(on: date(30), today: date(23), calendar: calendar), chest)
    }

    func testRotationCanDeferAndOnlyAdvancesOnceAfterCompletion() {
        let push = TrainingSession(name: "推")
        let pull = TrainingSession(name: "拉")
        var plan = Plan(mode: .rotation, rotation: [push, pull],
                        rotationDays: [.monday, .wednesday, .friday])
        XCTAssertEqual(plan.session(on: date(23), today: date(23), calendar: calendar), push)
        XCTAssertEqual(plan.postpone(from: date(23), calendar: calendar),
                       calendar.startOfDay(for: date(25)))
        XCTAssertNil(plan.session(on: date(23), today: date(23), calendar: calendar))
        XCTAssertEqual(plan.session(on: date(25), today: date(23), calendar: calendar), push)
        XCTAssertEqual(plan.session(on: date(25), today: date(25), calendar: calendar), push)
        plan.advance(on: date(25), calendar: calendar)
        plan.advance(on: date(25), calendar: calendar)
        XCTAssertNil(plan.session(on: date(25), today: date(25), calendar: calendar))
        XCTAssertEqual(plan.session(on: date(27), today: date(25), calendar: calendar), pull)
    }

    func testMissedTrainingDayDoesNotChangeRotationCursor() {
        let push = TrainingSession(name: "推")
        let pull = TrainingSession(name: "拉")
        let plan = Plan(mode: .rotation, rotation: [push, pull],
                        rotationDays: [.monday, .wednesday])
        XCTAssertEqual(plan.session(on: date(25), today: date(23), calendar: calendar), pull)
        XCTAssertEqual(plan.session(on: date(25), today: date(25), calendar: calendar), push)
    }

    func testHighCarbPreferenceAndSampleAllergenFiltering() {
        var athlete = Athlete()
        athlete.highCarbDays = [Weekday.on(.now)]
        athlete.exclusions = ["鸡蛋"]
        XCTAssertEqual(Menu.ranked(.breakfast, profile: athlete).first?.id, "bean")
        XCTAssertFalse(Menu.ranked(.breakfast, profile: athlete).contains { $0.id == "egg" })
        athlete.mealBudget = 10
        XCTAssertTrue(Menu.ranked(.breakfast, profile: athlete).isEmpty)
    }

    func testPlanWithDateOverridesRoundTrips() throws {
        var plan = Plan(fixed: [.monday: TrainingSession(name: "胸日")])
        XCTAssertNotNil(plan.postpone(from: date(23), calendar: calendar))
        let data = try JSONEncoder().encode(plan)
        XCTAssertEqual(try JSONDecoder().decode(Plan.self, from: data), plan)
    }
}
