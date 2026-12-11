import Foundation

struct TrainingReview {
    struct Action: Hashable {
        let name: String
        let unit: String
        init(_ name: String, _ unit: String) {
            self.name = LibraryMovement.recordName(name)
            self.unit = unit
        }
    }

    struct Dose {
        var sets = 0
        var amount = 0
        var loads = Set<Double>()
        var hasUnknownLoad = false

        mutating func add(sets: Int, amount: Int, kilograms: Double?) {
            self.sets += sets
            self.amount += sets * amount
            if let kilograms { loads.insert(kilograms) } else { hasUnknownLoad = true }
        }

        func label(unit: String) -> String {
            guard sets > 0 else { return "未记组" }
            var text = "\(sets) 组，共 \(amount) \(unit)"
            if unit == "次", let low = loads.min(), let high = loads.max() {
                let load = low == high ? low.formatted() : "\(low.formatted())–\(high.formatted())"
                text += " · \(load) kg" + (hasUnknownLoad ? "（部分组）" : "")
            }
            return text
        }
    }

    struct Row: Identifiable {
        let id: Action
        let target: Dose?
        let actual: Dose
        let prior: Dose?
        let priorDate: Date?
    }

    let rows: [Row]
    let next: String?

    struct Visit: Identifiable {
        let id: UUID
        let date: Date
        let title: String
        let sets: [SetRecord]
    }

    static func visits(for name: String, unit: String, before start: Date, in logs: [WorkoutLog]) -> [Visit] {
        let key = LibraryMovement.nameKey(name)
        guard !key.isEmpty else { return [] }
        return logs.compactMap { log -> Visit? in
            let finished = log.finishedAt ?? log.date
            guard finished < start else { return nil }
            let matches = log.sets.filter { $0.unit == unit && LibraryMovement.nameKey($0.exercise) == key }
            guard !matches.isEmpty else { return nil }
            return Visit(id: log.id, date: finished, title: log.name, sets: matches)
        }.sorted { $0.date > $1.date }
    }

    init(log: WorkoutLog, history: [WorkoutLog]) {
        var order: [Action] = []
        var targets: [Action: Dose] = [:]
        for exercise in log.plannedExercises ?? [] where exercise.sets > 0 && exercise.reps > 0 {
            let key = Action(exercise.name, exercise.unit)
            if targets[key] == nil { order.append(key) }
            targets[key, default: Dose()].add(sets: exercise.sets, amount: exercise.reps, kilograms: exercise.kilograms)
        }
        let actual = Self.doses(log.sets)
        for record in log.sets {
            let key = Action(record.exercise, record.unit)
            if !order.contains(key) { order.append(key) }
        }
        let end = log.finishedAt ?? log.date
        var previous: [Action: (Dose, Date)] = [:]
        var needed = Set(order)
        for old in history.filter({ $0.id != log.id && ($0.finishedAt ?? $0.date) < end })
            .sorted(by: { ($0.finishedAt ?? $0.date) > ($1.finishedAt ?? $1.date) }) {
            if needed.isEmpty { break }
            for (key, dose) in Self.doses(old.sets) where needed.remove(key) != nil {
                previous[key] = (dose, old.date)
            }
        }
        let comparisons = order.map { key in
            Row(id: key, target: targets[key], actual: actual[key] ?? Dose(),
                prior: previous[key]?.0, priorDate: previous[key]?.1)
        }
        rows = comparisons
        if let row = comparisons.first(where: { row in
            guard let target = row.target else { return false }
            return row.actual.sets < target.sets || row.actual.amount < target.amount
        }), let target = row.target {
            next = "\(row.id.name)原定 \(target.label(unit: row.id.unit))，本次\(row.actual.sets == 0 ? "没有手动记组" : "记了 " + row.actual.label(unit: row.id.unit))。下次开练前，先核对这项的组数和每组目标。"
        } else if let row = comparisons.first(where: { $0.actual.sets > 0 }) {
            next = "下次练\(row.id.name)时，用本次的 \(row.actual.label(unit: row.id.unit)) 作对照，逐组记下实做\(row.id.unit == "次" ? "次数和负重" : "时长")。"
        } else { next = nil }
    }

    private static func doses(_ records: [SetRecord]) -> [Action: Dose] {
        var result: [Action: Dose] = [:]
        for record in records {
            result[Action(record.exercise, record.unit), default: Dose()].add(sets: 1, amount: record.reps, kilograms: record.kilograms)
        }
        return result
    }
}
