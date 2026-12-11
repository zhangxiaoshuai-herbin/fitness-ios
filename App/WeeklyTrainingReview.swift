import Foundation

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
    var trainingDays: Int { days.filter { !$0.logs.isEmpty }.count }
    var sessions: Int { days.reduce(0) { $0 + $1.logs.count } }
    var plannedDays: Int { days.filter { $0.planned != nil }.count }
    var completedPlanDays: Int { days.filter(\.completedPlan).count }

    static func monday(containing date: Date, calendar: Calendar = .current) -> Date {
        let day = calendar.startOfDay(for: date)
        let offset = (calendar.component(.weekday, from: day) + 5) % 7
        return calendar.date(byAdding: .day, value: -offset, to: day) ?? day
    }

    init(week: Date, today: Date, logs: [WorkoutLog], plan: Plan, calendar: Calendar = .current) {
        let start = Self.monday(containing: week, calendar: calendar)
        let currentWeek = start == Self.monday(containing: today, calendar: calendar)
        includesSchedule = currentWeek
        let byDay = Dictionary(grouping: logs) { calendar.startOfDay(for: $0.date) }
        days = (0..<7).compactMap { offset in
            guard let value = calendar.date(byAdding: .day, value: offset, to: start) else { return nil }
            let date = calendar.startOfDay(for: value)
            let records = (byDay[date] ?? []).sorted { ($0.finishedAt ?? $0.date) > ($1.finishedAt ?? $1.date) }
            guard currentWeek else { return Day(date: date, planned: nil, logs: records) }
            let finishedPlan = records.first(where: \.withinPlan)?.name
            let scheduled = plan.session(on: date, today: today, calendar: calendar)?.name
            let rotatingSlot = plan.mode == .rotation && !plan.rotation.isEmpty &&
                plan.rotationDays.contains(Weekday.on(date, calendar: calendar)) &&
                !(plan.rotationDeferredDay.map { calendar.isDate($0, inSameDayAs: date) } ?? false)
            return Day(date: date, planned: finishedPlan ?? scheduled ?? (rotatingSlot ? "轮转训练" : nil), logs: records)
        }
    }
}
