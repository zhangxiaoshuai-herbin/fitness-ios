import XCTest
@testable import Fitness

final class MealPageSelectionTests: XCTestCase {
    func testEntryAndClockChangesFollowTheNextMealUnlessExplicitlyChosen() {
        var selection = MealPageSelection()
        let now = Date.now
        selection.enter(at: now)
        XCTAssertEqual(selection.slot(at: now, remaining: [.lunch, .dinner]), .lunch)
        XCTAssertEqual(selection.slot(at: now, remaining: [.dinner]), .dinner)
        selection.selectMeal(.breakfast)
        selection.refresh(at: now)
        XCTAssertEqual(selection.slot(at: now, remaining: [.dinner]), .breakfast)
        selection.enter(at: now)
        XCTAssertEqual(selection.slot(at: now, remaining: []), .dinner)
        selection.enter(at: now, focus: .lunch)
        XCTAssertEqual(selection.slot(at: now, remaining: [.breakfast, .lunch]), .lunch)
    }

    func testMidnightFollowsTodayButNeverChangesAPastSelection() throws {
        let today = Calendar.current.startOfDay(for: Date.now)
        let tomorrow = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 1, to: today))
        var selection = MealPageSelection()
        selection.enter(at: today, focus: .dinner)
        selection.refresh(at: tomorrow)
        XCTAssertNil(selection.pinnedDay)
        XCTAssertEqual(selection.slot(at: tomorrow, remaining: Meal.allCases), .breakfast)
        selection.selectDay(today, now: tomorrow)
        selection.selectMeal(.lunch)
        selection.refresh(at: tomorrow.addingTimeInterval(36 * 3600))
        XCTAssertEqual(selection.pinnedDay, today)
        XCTAssertEqual(selection.slot(at: tomorrow, remaining: [.dinner]), .lunch)
        selection.enter(at: tomorrow)
        XCTAssertNil(selection.pinnedDay)
        XCTAssertNil(selection.manual)
    }

    func testRepeatedDishKeepsMostRecentDayEvenAcrossClockChanges() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let date = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 9)))
        let recent = MealHistory.recency(before: date, calendar: calendar) { past in
            switch calendar.component(.day, from: past) {
            case 8: "  豆腐饭  "
            case 7: "鸡丝粥"
            case 6: "豆腐饭"
            default: "牛肉饭"
            }
        }
        XCTAssertEqual(recent, ["豆腐饭": 3, "鸡丝粥": 2])
    }
}
