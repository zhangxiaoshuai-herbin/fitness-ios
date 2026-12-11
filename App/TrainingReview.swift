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
        let progress: PlanProgress?
    }

    struct PlanProgress {
        var planned = 0
        var recorded = 0
        var met = 0
        var missingWeight = 0

        var label: String { "\(met) / \(planned) 组达到目标" }
    }

    let rows: [Row]
    let next: String?
    let planProgress: PlanProgress

    struct Visit: Identifiable {
        let id: UUID
        let date: Date
        let title: String
        let sets: [SetRecord]

        var totalAmount: Int { sets.reduce(0) { $0 + $1.reps } }
        var maximumRecordedWeight: Double? {
            sets.compactMap { $0.unit == "次" ? $0.kilograms : nil }.filter { (0...1000).contains($0) }.max()
        }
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
        var plannedByAction: [Action: [Exercise]] = [:]
        for exercise in log.plannedExercises ?? [] where exercise.sets > 0 && exercise.reps > 0 {
            let key = Action(exercise.name, exercise.unit)
            if targets[key] == nil { order.append(key) }
            targets[key, default: Dose()].add(sets: exercise.sets, amount: exercise.reps, kilograms: exercise.kilograms)
            plannedByAction[key, default: []].append(exercise)
        }
        let actual = Self.doses(log.sets)
        let recordedByAction = Dictionary(grouping: log.sets) { Action($0.exercise, $0.unit) }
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
            let progress = plannedByAction[key].map {
                Self.progress(plans: $0, records: recordedByAction[key] ?? [])
            }
            return Row(id: key, target: targets[key], actual: actual[key] ?? Dose(),
                       prior: previous[key]?.0, priorDate: previous[key]?.1, progress: progress)
        }
        rows = comparisons
        planProgress = comparisons.compactMap(\.progress).reduce(into: PlanProgress()) { sum, item in
            sum.planned += item.planned
            sum.recorded += item.recorded
            sum.met += item.met
            sum.missingWeight += item.missingWeight
        }
        if let row = comparisons.first(where: { $0.progress.map { $0.met < $0.planned } ?? false }),
           let progress = row.progress {
            if progress.recorded == 0, let target = row.target {
                let source = log.referenceDate == nil ? "原定" : "参考"
                next = "\(row.id.name)\(source) \(target.label(unit: row.id.unit))，本次没有记组。"
            } else if progress.missingWeight > 0 {
                next = "\(row.id.name)有 \(progress.missingWeight) 组未填目标要求的重量，下次记组时也填上重量。"
            } else {
                next = "\(row.id.name)本次\(progress.label)。下次开练前，可核对这项的每组目标。"
            }
        } else if let row = comparisons.first(where: { $0.actual.sets > 0 }) {
            next = "下次练\(row.id.name)时，用本次的 \(row.actual.label(unit: row.id.unit)) 作对照，逐组记下实做\(row.id.unit == "次" ? "次数和负重" : "时长")。"
        } else { next = nil }
    }

    private static func progress(plans: [Exercise], records: [SetRecord]) -> PlanProgress {
        let planned = plans.reduce(0) { $0 + $1.sets }
        var progress = PlanProgress(planned: planned, recorded: min(planned, records.count))
        var offset = 0
        for exercise in plans {
            let count = min(exercise.sets, records.count - offset)
            if count <= 0 { break }
            for record in records[offset..<(offset + count)] {
                guard record.reps >= exercise.reps else { continue }
                if exercise.unit == "次", let required = exercise.kilograms, required > 0 {
                    guard let weight = record.kilograms else { progress.missingWeight += 1; continue }
                    guard weight >= required else { continue }
                }
                progress.met += 1
            }
            offset += count
        }
        return progress
    }

    private static func doses(_ records: [SetRecord]) -> [Action: Dose] {
        var result: [Action: Dose] = [:]
        for record in records {
            result[Action(record.exercise, record.unit), default: Dose()].add(sets: 1, amount: record.reps, kilograms: record.kilograms)
        }
        return result
    }
}
