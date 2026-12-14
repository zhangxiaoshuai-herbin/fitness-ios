import XCTest
@testable import Fitness

final class PlanEditingTests: XCTestCase {
    func testMoveAndSwapKeepTheWholeWorkoutAndOnlyCompatiblePostponements() throws {
        let calendar = Calendar(identifier: .gregorian)
        let monday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 7)))
        let friday = try XCTUnwrap(calendar.date(byAdding: .day, value: 4, to: monday))
        let chest = TrainingSession(name: "胸日", exercises: [Exercise(name: "卧推", sets: 4, reps: 6, kilograms: 42.5)])
        let legs = TrainingSession(name: "腿日", exercises: [Exercise(name: "深蹲")])
        var saved = Plan(fixed: [.monday: chest, .friday: legs])
        let tuesday = try XCTUnwrap(saved.postpone(from: monday, calendar: calendar))
        let saturday = try XCTUnwrap(saved.postpone(from: friday, calendar: calendar))

        var edited = saved
        edited.moveTrainingDay(from: .friday, to: .wednesday)
        edited.fixed[.monday]?.exercises[0].sets = 5
        edited.preserveProgress(from: saved, calendar: calendar)
        XCTAssertNil(edited.fixed[.friday])
        XCTAssertEqual(edited.fixed[.wednesday], legs)
        XCTAssertEqual(edited.moved, [monday: tuesday])
        XCTAssertEqual(edited.session(on: tuesday, calendar: calendar)?.exercises.first?.sets, 5)
        XCTAssertNil(edited.session(on: saturday, calendar: calendar))

        edited.moveTrainingDay(from: .wednesday, to: .monday)
        edited.preserveProgress(from: saved, calendar: calendar)
        XCTAssertEqual(edited.fixed[.monday], legs)
        XCTAssertEqual(edited.fixed[.wednesday]?.exercises.first?.kilograms, 42.5)
        XCTAssertEqual(edited.fixed[.wednesday]?.id, chest.id)
        XCTAssertTrue(edited.moved.isEmpty)

        var occupied = saved
        occupied.moveTrainingDay(from: .friday, to: .tuesday)
        occupied.preserveProgress(from: saved, calendar: calendar)
        XCTAssertEqual(occupied.session(on: tuesday, calendar: calendar), legs)
        XCTAssertTrue(occupied.moved.isEmpty)
    }

    func testRotationEditsPreserveTheNextSurvivingSessionAndConsumedDay() throws {
        let sessions = ["推", "拉", "腿"].map { TrainingSession(name: $0) }
        let today = Calendar.current.startOfDay(for: .now)
        let saved = Plan(mode: .rotation, rotation: sessions, rotationDays: Set(Weekday.allCases),
                         cursor: 2, lastProgressDay: today)
        var edited = saved
        edited.rotation.swapAt(1, 2)
        edited.preserveProgress(from: saved)
        XCTAssertEqual(edited.rotation[edited.cursor], sessions[2])
        XCTAssertNil(edited.session(on: today, today: today))

        edited.rotation = [sessions[1], sessions[0]]
        edited.preserveProgress(from: saved)
        XCTAssertEqual(edited.rotation[edited.cursor], sessions[0])
        let tomorrow = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 1, to: today))
        XCTAssertEqual(edited.session(on: tomorrow, today: today), sessions[0])
        XCTAssertEqual(try JSONDecoder().decode(Plan.self, from: JSONEncoder().encode(edited)), edited)
    }
}
