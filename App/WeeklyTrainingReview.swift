import Foundation

struct WeeklySchedule: Codable, Equatable {
    let start: Date
    let firstRecordedDay: Int
    var titles: [String?]

    static func key(for date: Date, calendar: Calendar = .current) -> String {
        let monday = WeeklyTrainingReview.monday(containing: date, calendar: calendar)
        let parts = calendar.dateComponents([.year, .month, .day], from: monday)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }

    static func recording(_ plan: Plan, on today: Date, completedToday: String?, previous: Self?,
                          calendar: Calendar = .current) -> Self? {
        guard previous != nil || !plan.isEmpty else { return nil }
        let start = WeeklyTrainingReview.monday(containing: today, calendar: calendar)
        let weekday = (calendar.component(.weekday, from: today) + 5) % 7
        var week = previous ?? Self(start: start, firstRecordedDay: weekday, titles: Array(repeating: nil, count: 7))
        for offset in weekday..<week.titles.count {
            guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { continue }
            let scheduled = plan.session(on: day, today: today, calendar: calendar)?.name
            week.titles[offset] = offset == weekday ? (completedToday ?? scheduled) : scheduled
        }
        return week
    }
}

struct WeeklyTrainingReview {
    struct Day: Identifiable {
        let date: Date
        let planned: String?
        let logs: [WorkoutLog]

        var id: Date { date }
        var completedPlan: Bool { logs.contains(where: \.withinPlan) }
    }

    let days: [Day]
    let includesSchedule: Bool
    let scheduleRecordedFrom: Date?
    var trainingDays: Int { days.filter { !$0.logs.isEmpty }.count }
    var sessions: Int { days.reduce(0) { $0 + $1.logs.count } }
    var plannedDays: Int { days.filter { $0.planned != nil }.count }
    var completedPlanDays: Int { days.filter(\.completedPlan).count }

    static func monday(containing date: Date, calendar: Calendar = .current) -> Date {
        let day = calendar.startOfDay(for: date)
        let offset = (calendar.component(.weekday, from: day) + 5) % 7
        return calendar.date(byAdding: .day, value: -offset, to: day) ?? day
    }

    init(week: Date, today: Date, logs: [WorkoutLog], plan: Plan,
         schedule: WeeklySchedule? = nil, calendar: Calendar = .current) {
        let start = Self.monday(containing: week, calendar: calendar)
        let currentWeek = start == Self.monday(containing: today, calendar: calendar)
        let todayStart = calendar.startOfDay(for: today)
        includesSchedule = currentWeek || schedule != nil
        scheduleRecordedFrom = schedule.flatMap {
            $0.firstRecordedDay > 0 ? calendar.date(byAdding: .day, value: $0.firstRecordedDay, to: start) : nil
        }
        let end = calendar.date(byAdding: .day, value: 7, to: start) ?? .distantFuture
        let byDay = Dictionary(grouping: logs.lazy.filter { $0.date >= start && $0.date < end }) {
            calendar.startOfDay(for: $0.date)
        }
        days = (0..<7).compactMap { offset in
            guard let value = calendar.date(byAdding: .day, value: offset, to: start) else { return nil }
            let date = calendar.startOfDay(for: value)
            let records = (byDay[date] ?? []).sorted { ($0.finishedAt ?? $0.date) > ($1.finishedAt ?? $1.date) }
            let finishedPlan = records.first(where: \.withinPlan)?.name
            if let schedule, schedule.titles.indices.contains(offset) {
                // A missed slot does not advance the rotation. Use the same projection as
                // the workout launcher for remaining days, without rewriting history.
                let liveRotation = currentWeek && plan.mode == .rotation && date >= todayStart
                let title = liveRotation ? plan.session(on: date, today: today, calendar: calendar)?.name
                                         : schedule.titles[offset]
                return Day(date: date, planned: finishedPlan ?? title, logs: records)
            }
            guard currentWeek else { return Day(date: date, planned: nil, logs: records) }
            let scheduled = plan.session(on: date, today: today, calendar: calendar)?.name
            let rotatingSlot = plan.mode == .rotation && !plan.rotation.isEmpty &&
                plan.rotationDays.contains(Weekday.on(date, calendar: calendar)) &&
                !(plan.rotationDeferredDay.map { calendar.isDate($0, inSameDayAs: date) } ?? false)
            return Day(date: date, planned: finishedPlan ?? scheduled ?? (rotatingSlot ? "轮转训练" : nil), logs: records)
        }
    }
}
