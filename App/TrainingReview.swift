import Foundation

struct TrainingReview {
    struct Action: Hashable {
        let name: String
        let unit: String
        private let key: String
        fileprivate var hasName: Bool { !key.isEmpty }

        init(_ name: String, _ unit: String) {
            self.name = LibraryMovement.recordName(name.trimmingCharacters(in: .whitespacesAndNewlines))
            key = LibraryMovement.nameKey(name)
            self.unit = unit
        }

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.key == rhs.key && lhs.unit == rhs.unit
        }

        func hash(into hasher: inout Hasher) {
            hasher.combine(key)
            hasher.combine(unit)
        }
    }

    // A first-time movement may require scanning the entire history. Normalize
    // each spelling and unit once per scan, never retaining sets across edits.
    private struct HistoryActions {
        private struct Raw: Hashable {
            let name: String
            let unit: String
        }

        private var resolved: [Raw: Action] = [:]

        mutating func action(for record: SetRecord) -> Action {
            let raw = Raw(name: record.exercise, unit: record.unit)
            if let action = resolved[raw] { return action }
            let action = Action(raw.name, raw.unit)
            resolved[raw] = action
            return action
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
        let comparison: String?
    }

    private static func comparison(_ actual: Dose, prior: Dose?, unit: String) -> String? {
        guard actual.sets > 0, let prior, prior.sets > 0 else { return nil }
        let difference = actual.sets - prior.sets
        if difference != 0 {
            return "比上次\(difference > 0 ? "多" : "少")记了 \(abs(difference)) 组"
        }

        let count = "同为 \(actual.sets) 组"
        var note = ""
        if unit == "次" {
            if actual.loads.isEmpty && prior.loads.isEmpty {
                note = " · 两次都未填重量"
            } else if actual.hasUnknownLoad || prior.hasUnknownLoad {
                return count + " · 重量记录不全，暂不比较次数"
            } else if actual.loads.count > 1 || prior.loads.count > 1 {
                return count + " · 有不同重量的组，建议逐组对照"
            } else if actual.loads != prior.loads {
                return count + " · 两次负重不同，暂不比较次数"
            }
        }
        let delta = actual.amount - prior.amount
        if delta == 0 { return count + " · 与上次一样，共 \(actual.amount) \(unit)" + note }
        return count + " · 比上次\(delta > 0 ? "多" : "少") \(abs(delta)) \(unit)" + note
    }

    struct PlanProgress {
        var planned = 0
        var recorded = 0
        var met = 0
        var missingWeight = 0
        var unrecorded: Int { planned - recorded }
        var belowTarget: Int { recorded - met - missingWeight }

        fileprivate var firstMissingWeight: Int?
        fileprivate var firstShortfall: String?

        var label: String {
            var notes: [String] = []
            if met > 0 { notes.append("\(met) 组达标") }
            if belowTarget > 0 { notes.append("\(belowTarget) 组低于目标") }
            if missingWeight > 0 { notes.append("\(missingWeight) 组未填重量") }
            if unrecorded > 0 { notes.append("\(unrecorded) 组没记") }
            return notes.joined(separator: " · ")
        }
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
        let key = Action(name, unit)
        guard key.hasName else { return [] }
        var actions = HistoryActions()
        return logs.compactMap { log -> Visit? in
            let finished = log.finishedAt ?? log.date
            guard finished < start else { return nil }
            let matches = log.sets.filter { $0.unit == unit && actions.action(for: $0) == key }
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
        let relevant = Set(order)
        var historyActions = HistoryActions()
        // History may be unsorted. Once every action has a match, skip any
        // session older than the oldest match without inspecting its sets.
        var cutoff: Date?
        for old in history where old.id != log.id && !relevant.isEmpty {
            let finished = old.finishedAt ?? old.date
            guard finished < end else { continue }
            if let cutoff, finished <= cutoff { continue }
            var matches: [Action: Dose] = [:]
            for record in old.sets {
                let key = historyActions.action(for: record)
                guard relevant.contains(key) else { continue }
                if let prior = previous[key], prior.1 >= finished { continue }
                matches[key, default: Dose()].add(sets: 1, amount: record.reps, kilograms: record.kilograms)
            }
            for (key, dose) in matches { previous[key] = (dose, finished) }
            if !matches.isEmpty && previous.count == relevant.count {
                cutoff = previous.values.lazy.map { $0.1 }.min()
            }
        }
        let comparisons = order.map { key in
            let progress = plannedByAction[key].map {
                Self.progress(plans: $0, records: recordedByAction[key] ?? [])
            }
            let dose = actual[key] ?? Dose()
            let prior = previous[key]
            return Row(id: key, target: targets[key], actual: dose,
                       prior: prior?.0, priorDate: prior?.1, progress: progress,
                       comparison: Self.comparison(dose, prior: prior?.0, unit: key.unit))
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
            } else if let index = progress.firstMissingWeight {
                next = "\(row.id.name)第 \(index) 组未填目标要求的重量。还记得的话，点这组旁的铅笔补上。"
            } else if let shortfall = progress.firstShortfall {
                next = "\(row.id.name)\(shortfall)"
            } else {
                next = "\(row.id.name)记了 \(progress.recorded) 组，还有 \(progress.unrecorded) 组没记。可以先核对记录。"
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
            for index in offset..<(offset + count) {
                let record = records[index]
                // A known shortfall in reps/time is conclusive, even if
                // weight is also blank. Never count a planned set twice.
                guard record.reps >= exercise.reps else {
                    if progress.firstShortfall == nil {
                        progress.firstShortfall = "第 \(index + 1) 组记录了 \(record.reps) \(record.unit)，目标是 \(exercise.reps) \(record.unit)。"
                    }
                    continue
                }
                if exercise.unit == "次", let required = exercise.kilograms, required > 0 {
                    guard let weight = record.kilograms else {
                        progress.missingWeight += 1
                        if progress.firstMissingWeight == nil { progress.firstMissingWeight = index + 1 }
                        continue
                    }
                    guard weight >= required else {
                        if progress.firstShortfall == nil {
                            progress.firstShortfall = "第 \(index + 1) 组记录了 \(weight.formatted()) kg，目标是 \(required.formatted()) kg。"
                        }
                        continue
                    }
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
