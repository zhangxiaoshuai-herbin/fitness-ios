import XCTest
import UIKit
@testable import Fitness

final class DiaryDayTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        return calendar
    }

    private func date(_ day: Int, _ hour: Int = 12) throws -> Date {
        try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour)))
    }

    func testMidnightFollowsTodayButKeepsAnExplicitSelectionUntilNextWeek() throws {
        let monday = try date(14, 23)
        let tuesday = try date(15, 0)
        var selection = DiarySelection(now: monday, calendar: calendar)
        selection.refresh(at: tuesday, calendar: calendar)
        XCTAssertEqual(selection.selected, tuesday)
        selection.selected = monday
        selection.refresh(at: try date(16), calendar: calendar)
        XCTAssertEqual(selection.selected, monday)
        let nextWeek = try date(21, 0)
        selection.refresh(at: nextWeek, calendar: calendar)
        XCTAssertEqual(selection.selected, nextWeek)
        selection.selected = try date(23)
        var changed = calendar
        changed.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: -8 * 3600))
        selection.refresh(at: nextWeek, calendar: changed)
        XCTAssertEqual(selection.selected, nextWeek)
    }

    func testDiaryPrioritiesAndFreeSessionsDoNotDisplaceTodaysPlan() throws {
        let today = try date(14)
        let course = TrainingSession(name: "胸日")
        let plan = Plan(fixed: [.monday: course])
        let free = WorkoutLog(date: today, name: "散步", sets: [], withinPlan: false)
        let done = WorkoutLog(date: today, name: course.name, sets: [], withinPlan: true)
        let draft = WorkoutDraft(id: UUID(), startedAt: try date(13), session: course, withinPlan: true)
        func state(_ plan: Plan, logs: [WorkoutLog] = [], progress: WorkoutDraft? = nil) -> DiaryDay {
            let day = WeeklyTrainingReview.Day(date: calendar.startOfDay(for: today), planned: nil, logs: logs)
            return DiaryDay(day: day, today: today, plan: plan, draft: progress, calendar: calendar)
        }
        guard case .first = state(Plan()),
              case .rest = state(Plan(fixed: [.friday: course])),
              case .planned(let session) = state(plan, logs: [free]),
              case .finished(let latest) = state(plan, logs: [free, done]),
              case .active(let active) = state(plan, logs: [done], progress: draft),
              case .finished = state(Plan(), logs: [free])
        else { return XCTFail("Incorrect action for today's plan, free workout or saved draft") }
        XCTAssertEqual(session.id, course.id)
        XCTAssertEqual(latest.id, free.id)
        XCTAssertEqual(active.id, draft.id)
        for offset in [-1, 1] {
            let other = WeeklyTrainingReview.Day(date: try date(14 + offset), planned: nil, logs: [])
            let value = DiaryDay(day: other, today: today, plan: plan, draft: draft, calendar: calendar)
            if offset == -1 {
                guard case .past = value else { return XCTFail("History offered a workout") }
            } else {
                guard case .unscheduled = value else { return XCTFail("Future day offered a workout") }
            }
        }
    }

    func testDiaryCountsOnlyConfirmedSetsForTheResumedMovementAndUnit() {
        var draft = WorkoutDraft(id: UUID(), startedAt: .now, session: TrainingSession(name: "自由训练"), withinPlan: false)
        draft.sets = [
            SetRecord(exercise: "深蹲", reps: 8, kilograms: 30),
            SetRecord(exercise: "深蹲", reps: 30, kilograms: nil, timed: true, timeUnit: "秒"),
            SetRecord(exercise: "深蹲", reps: 6, kilograms: 35),
            SetRecord(exercise: "卧推", reps: 8, kilograms: 20)
        ]
        XCTAssertEqual(draft.diaryProgress, "卧推 · 已记 1 组")
        draft.session.exercises = [Exercise(name: "卧推"), Exercise(name: "深蹲")]
        draft.exerciseIndex = 1
        XCTAssertEqual(draft.diaryProgress, "深蹲 · 已记 2 组")
        draft.exerciseIndex = 99
        XCTAssertEqual(draft.diaryProgress, "卧推 · 已记 1 组")
    }

    @MainActor
    func testDiaryArtworkDecodesFromTheAppBundleOffline() throws {
        for name in ["DayLoop", "MealBowl", "RestCat"] {
            XCTAssertNotNil(UIImage(named: name), "Missing artwork: \(name)")
        }
        for name in ["hero-life", "note-gym", "note-food", "note-track", "note-log"] {
            let image = try XCTUnwrap(DiaryPhoto.image(named: name), name)
            XCTAssertGreaterThan(image.size.width, 150)
        }
    }
}
