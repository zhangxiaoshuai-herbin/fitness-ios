import CoreGraphics

/// Runs Vision off the capture view. Only a transient match crosses back.
actor TripodReader {
    func read(_ image: CGImage, matching appearance: TrainingAppearance) throws -> TripodShutter.Observation {
        let frame = try ClipPoseReader.trainingPortrait(image, requireSolo: true)
        return compare(frame, with: appearance)
    }

    func compare(_ frame: PoseFrame, with appearance: TrainingAppearance) -> TripodShutter.Observation {
        if frame.people.isEmpty { return .empty }
        guard frame.people.count == 1, frame.association.isDistinct(0) else { return .ambiguous }
        guard appearance.match(in: frame) == 0 else { return .empty }
        return .wearer(frame.people[0].box)
    }
}
