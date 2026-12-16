import Foundation

/// Keep the selected date separate from the clock. Moving to a new week
/// must never leave the card pointing outside the visible seven days.
struct DiarySelection {
    private(set) var today: Date
    var selected: Date
    private var zone: TimeZone

    init(now: Date = .now, calendar: Calendar = .current) {
        today = now
        selected = now
        zone = calendar.timeZone
    }

    mutating func refresh(at now: Date, calendar: Calendar = .current) {
        let changedWeek = WeeklyTrainingReview.monday(containing: selected, calendar: calendar)
            != WeeklyTrainingReview.monday(containing: now, calendar: calendar)
        if zone != calendar.timeZone || calendar.isDate(selected, inSameDayAs: today) || changedWeek {
            selected = now
        }
        zone = calendar.timeZone
        today = now
    }
}

enum DiaryDay {
    case first, rest, past, unscheduled
    case planned(TrainingSession)
    case active(WorkoutDraft)
    case finished(WorkoutLog)

    init(day: WeeklyTrainingReview.Day, today: Date, plan: Plan,
         draft: WorkoutDraft?, calendar: Calendar = .current) {
        let current = calendar.isDate(day.date, inSameDayAs: today)
        if current, let draft {
            self = .active(draft)
        } else if day.date < calendar.startOfDay(for: today) {
            self = .past
        } else if !day.completedPlan, let session = plan.session(on: day.date, today: today, calendar: calendar) {
            // A free session does not consume the planned one. Its report is still listed below.
            self = .planned(session)
        } else if let log = day.logs.first {
            self = .finished(log)
        } else if !current {
            self = .unscheduled
        } else {
            self = plan.isEmpty ? .first : .rest
        }
    }
}

extension WorkoutDraft {
    var diaryProgress: String {
        // Match the movement restored by WorkoutRecorder. A repeat session may have
        // multiple loads for the same movement, so show the total for this exercise.
        let list = session.exercises
        let planned = list.indices.contains(exerciseIndex) ? list[exerciseIndex] : nil
        guard let name = planned?.name ?? sets.last?.exercise else { return "还没记组，随时可以接着练" }
        let unit = planned?.unit ?? sets.last?.unit
        let key = LibraryMovement.nameKey(name)
        let count = sets.filter { $0.unit == unit && LibraryMovement.nameKey($0.exercise) == key }.count
        return name + " · 已记 \(count) 组"
    }
}
