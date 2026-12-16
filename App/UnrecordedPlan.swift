import CryptoKit
import Foundation

extension WorkoutLog {
    /// Consume one planned slot per recorded set, in the same order as
    /// TrainingReview. A set below target still occupies its slot.
    var unrecordedSession: TrainingSession? {
        guard let plan = plannedExercises, !plan.isEmpty else { return nil }
        var credits: [TrainingReview.Action: Int] = [:]
        for record in sets {
            credits[TrainingReview.Action(record.exercise, record.unit), default: 0] += 1
        }

        var remaining: [Exercise] = []
        for var exercise in plan {
            let action = TrainingReview.Action(exercise.name, exercise.unit)
            guard !action.name.isEmpty, exercise.sets > 0, (1...3600).contains(exercise.reps),
                  exercise.kilograms.map({ (0...1000).contains($0) }) ?? true else { return nil }
            let recorded = credits[action, default: 0]
            let used = min(recorded, exercise.sets)
            credits[action] = recorded - used
            exercise.sets -= used
            if exercise.sets > 0 {
                if exercise.unit != "次" { exercise.kilograms = nil }
                remaining.append(exercise)
            }
        }
        guard !remaining.isEmpty else { return nil }

        // A correction can change the source without changing the number of
        // remaining sets. Bind the preview identity to the saved snapshot.
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(self) else { return nil }
        let bytes = Array(SHA256.hash(data: data).prefix(16))
        let previewID = NSUUID(uuidBytes: bytes) as UUID
        let suffix = " · 未记组"
        var title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if title.isEmpty { title = "未记组" }
        if title != "未记组" && !title.hasSuffix(suffix) { title += suffix }
        return TrainingSession(id: previewID, name: title, exercises: remaining)
    }
}
