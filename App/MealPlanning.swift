import Foundation

enum MealDisplay {
    case recorded(String)
    case unrecorded
    case suggestion(MealOption?)
}

enum MealHistory {
    // Only names actually recorded in this meal slot count. Merely seeing a
    // suggestion, opening a shop or eating a similar dish is not a match.
    static func recency(before date: Date, calendar: Calendar = .current,
                        entry: (Date) -> String?) -> [String: Int] {
        let start = calendar.startOfDay(for: date)
        var result: [String: Int] = [:]
        for offset in 1...3 {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: start),
                  let name = entry(day)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !name.isEmpty, result[name] == nil else { continue }
            result[name] = 4 - offset
        }
        return result
    }
}

extension FitnessStore {
    func mealDisplay(_ meal: Meal, on day: Date, now: Date = .now) -> MealDisplay {
        if let saved = eatenMeal(meal, date: day) { return .recorded(saved) }
        if Calendar.current.compare(day, to: now, toGranularity: .day) == .orderedAscending {
            return .unrecorded
        }
        return .suggestion(selectedMeal(meal, date: day))
    }
}

// A nil date follows today across midnight. An explicit selection stays on
// the requested date. Editors always keep a snapshot of the date they opened on.
struct MealPageSelection {
    private(set) var pinnedDay: Date?
    private(set) var manual: Meal?
    private var lastToday: Date?

    mutating func enter(at now: Date, focus: Meal? = nil) {
        pinnedDay = nil
        manual = focus
        lastToday = now
    }

    mutating func selectDay(_ date: Date, now: Date, calendar: Calendar = .current) {
        let slot = manual
        enter(at: now)
        if !calendar.isDate(date, inSameDayAs: now) {
            pinnedDay = calendar.startOfDay(for: date)
            manual = slot
        }
    }

    mutating func selectMeal(_ meal: Meal) { manual = meal }

    mutating func refresh(at now: Date, calendar: Calendar = .current) {
        if let lastToday, !calendar.isDate(lastToday, inSameDayAs: now), pinnedDay == nil {
            manual = nil
        }
        if let pinnedDay, calendar.isDate(pinnedDay, inSameDayAs: now) {
            self.pinnedDay = nil
        }
        lastToday = now
    }

    func slot(at now: Date, remaining: [Meal]) -> Meal {
        if let manual { return manual }
        if pinnedDay != nil { return .breakfast }
        return remaining.first ?? .dinner
    }
}
