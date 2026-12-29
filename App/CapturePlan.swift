import Foundation

/// A movement label is never a substitute for an explicitly supported analysis template.
struct CapturePlan: Equatable {
    let name: String?
    let suggestion: ImportedExercise

    init(name: String?, unit: String = "次") {
        let label = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.name = label.isEmpty ? nil : label
        suggestion = unit == "次" ? (ImportedExercise(rawValue: label) ?? .other) : .other
    }

    init(draft: WorkoutDraft?) {
        if let draft, draft.session.exercises.indices.contains(draft.exerciseIndex) {
            let item = draft.session.exercises[draft.exerciseIndex]
            self.init(name: item.name, unit: item.unit)
        } else {
            let last = draft?.sets.last
            self.init(name: last?.exercise, unit: last?.unit ?? "次")
        }
    }

    func scansForEquipment(_ choice: ImportedExercise) -> Bool {
        name == nil && choice == .other
    }

    func manualName(for choice: ImportedExercise) -> String? {
        choice == .other ? name : nil
    }

    func title(for choice: ImportedExercise) -> String {
        if let name = manualName(for: choice) { return "\(name) · 仅录像" }
        return choice.rawValue
    }

    func needsConfirmation(for preset: ImportedExercise?, selected: ImportedExercise) -> Bool {
        guard let preset, preset != .other, preset != selected else { return false }
        return name != nil || selected != .other
    }
}

extension TrainingClip {
    /// Safe even for imported legacy records. Only the station field grants counting.
    var displayStation: String {
        guard station == ImportedExercise.other.station,
              let name = manualMovement?.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty else { return station }
        return name
    }
}

enum PhoneFraming {
    static func ready(station: GymStation?, level: Bool, outlineReady: Bool, confirmed: Bool) -> Bool {
        level && (station == nil || station == .airSquat ? confirmed : outlineReady)
    }

    /// Corner guides for full-body framing. These are not equipment edges to detect.
    static let corners: [[CGPoint]] = [
        [CGPoint(x: 0.08, y: 0.16), CGPoint(x: 0.08, y: 0.07), CGPoint(x: 0.24, y: 0.07)],
        [CGPoint(x: 0.76, y: 0.07), CGPoint(x: 0.92, y: 0.07), CGPoint(x: 0.92, y: 0.16)],
        [CGPoint(x: 0.08, y: 0.84), CGPoint(x: 0.08, y: 0.93), CGPoint(x: 0.24, y: 0.93)],
        [CGPoint(x: 0.76, y: 0.93), CGPoint(x: 0.92, y: 0.93), CGPoint(x: 0.92, y: 0.84)]
    ]
}
