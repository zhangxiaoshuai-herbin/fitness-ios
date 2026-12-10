import AVFoundation
import Vision

struct PosePerson {
    let body: VNHumanBodyPoseObservation
    let torso: TorsoLocation
    let box: CGRect
}

struct PoseFrame {
    let image: CGImage
    let people: [PosePerson]
    let time: Double
    var association: PoseAssociation { PoseAssociation(torsos: people.map(\.torso), boxes: people.map(\.box)) }
}

enum PoseSide { case left, right }
private enum PoseSelectionError: Error { case overlappingPeople }

struct ClipPoseReader {
    let generator: AVAssetImageGenerator
    let usesKnee: Bool
    let usesBench: Bool

    init(asset: AVAsset, station: String) {
        generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 720, height: 720)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.08, preferredTimescale: 600)
        usesBench = station == GymStation.bench.rawValue
        usesKnee = station == GymStation.rack.rawValue
    }

    func frame(_ seconds: Double) async throws -> PoseFrame {
        try Task.checkCancellation()
        let sample = try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600))
        return try autoreleasepool {
            let pose = VNDetectHumanBodyPoseRequest()
            #if targetEnvironment(simulator)
            pose.usesCPUOnly = true
            #endif
            try VNImageRequestHandler(cgImage: sample.image, options: [:]).perform([pose])
            let people = (pose.results ?? []).compactMap { body -> PosePerson? in
                guard let points = try? body.recognizedPoints(.all) else { return nil }
                let core: [VNHumanBodyPoseObservation.JointName] = [.leftShoulder, .rightShoulder, .leftHip, .rightHip]
                let anchors = core.compactMap { points[$0] }.filter { $0.confidence >= 0.35 }
                guard anchors.count >= 2 else { return nil }
                let xs = anchors.map { $0.location.x }, ys = anchors.map { $0.location.y }
                let left = xs.min()!, bottom = ys.min()!
                let width = xs.max()! - left, height = ys.max()! - bottom
                let size = max(width, height)
                guard size > 0.045 else { return nil }
                let center = CGPoint(x: left + width/2, y: bottom + height/2)
                let box = CGRect(x: left, y: bottom, width: width, height: height)
                    .insetBy(dx: -max(0.015, size*0.15), dy: -max(0.015, size*0.15))
                    .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
                return PosePerson(body: body, torso: TorsoLocation(center: center, span: size), box: box)
            }.sorted { $0.torso.center.x < $1.torso.center.x }
            return PoseFrame(image: sample.image, people: people, time: sample.actualTime.seconds)
        }
    }

    func angle(_ person: PosePerson, side: PoseSide, image: CGImage) -> (angle: Double, confidence: Float)? {
        let joints: [VNHumanBodyPoseObservation.JointName]
        switch (usesKnee, side) {
        case (true, .left): joints = [.leftHip, .leftKnee, .leftAnkle]
        case (true, .right): joints = [.rightHip, .rightKnee, .rightAnkle]
        case (false, .left): joints = [.leftShoulder, .leftElbow, .leftWrist]
        case (false, .right): joints = [.rightShoulder, .rightElbow, .rightWrist]
        }
        let points = joints.compactMap { try? person.body.recognizedPoint($0) }
        guard points.count == 3, let score = points.map(\.confidence).min(), score >= 0.4 else { return nil }
        let p = points.map { CGPoint(x: $0.location.x * CGFloat(image.width), y: $0.location.y * CGFloat(image.height)) }
        guard let degrees = JointGeometry.angle(from: p[0], through: p[1], to: p[2]) else { return nil }
        return (degrees, score)
    }

    func analyze(seed: PoseFrame, index: Int, duration: Double,
                 trace: ((String) -> Void)? = nil,
                 progress: @escaping @Sendable (Double) async -> Void) async throws -> MotionReview {
        let started = ProcessInfo.processInfo.systemUptime
        guard seed.people.indices.contains(index) else { throw PoseSelectionError.overlappingPeople }
        let person = seed.people[index]
        var previous = seed
        var previousIndex = index
        guard seed.association.isDistinct(index) else { throw PoseSelectionError.overlappingPeople }
        if usesBench {
            return try await analyzeBench(seed: seed, index: index, duration: duration, trace: trace, progress: progress)
        }
        let left = angle(person, side: .left, image: seed.image)
        let right = angle(person, side: .right, image: seed.image)
        let side: PoseSide = (left?.confidence ?? 0) >= (right?.confidence ?? 0) ? .left : .right
        var counter = MovementCycle()
        let initial = angle(person, side: side, image: seed.image)
        _ = counter.add(angle: initial?.angle, at: seed.time)
        var visible = initial == nil ? 0 : 1
        var samples = 1, end = seed.time
        var stopReason: TrackingStop?
        var cycles: [ObservedCycle] = []
        let interval = 0.125
        var requested = seed.time + interval
        while requested < duration - 0.05 {
            let next = try await frame(requested)
            requested += interval
            try Task.checkCancellation()
            guard next.time > previous.time else { continue }
            let tracked = try trackingObservation(from: previous, index: previousIndex, to: next)
            let association = next.association
            let match = tracked.flatMap { optical in
                optical.confidence >= 0.6
                    ? previous.association.successor(of: previousIndex, in: association, tracked: optical.boundingBox)
                    : nil
            }
            if let trace {
                let centers = next.people.map { String(describing: $0.torso.center) + " span=" + String(describing: $0.torso.span) }
                trace("time=\(next.time) previous=\(previous.people[previousIndex].torso.center) confidence=\(tracked?.confidence ?? 0) tracked=\(String(describing: tracked?.boundingBox)) candidates=\(centers) chosen=\(String(describing: match))")
            }
            guard let match else {
                if next.people.isEmpty { stopReason = .personMissing }
                else if (tracked?.confidence ?? 0) < 0.6 { stopReason = .weakTrack }
                else { stopReason = .uncertainMatch }
                break
            }
            let target = next.people[match]
            previous = next
            previousIndex = match
            end = next.time
            samples += 1
            let value = angle(target, side: side, image: next.image)
            if value != nil { visible += 1 }
            if counter.add(angle: value?.angle, at: end), let cycle = counter.lastCompletion {
                cycles.append(cycle)
            }
            if samples.isMultiple(of: 4) { await progress(min(1, (end-seed.time)/max(interval,duration-seed.time))) }
        }
        return MotionReview(start: seed.time, end: end, completions: cycles.map(\.end),
                            visibleSamples: visible, samples: samples, interrupted: stopReason != nil,
                            processingSeconds: ProcessInfo.processInfo.systemUptime - started,
                            cycles: cycles, stopReason: stopReason)
    }

    // Start each optical match on the last torso confirmed by both Vision requests.
    // Carrying the optical rectangle indefinitely lets it drift onto stationary equipment.
    private func trackingObservation(from previous: PoseFrame, index: Int, to next: PoseFrame) throws -> VNDetectedObjectObservation? {
        try autoreleasepool {
            let box = previous.people[index].box
            let seed = VNDetectedObjectObservation(boundingBox: box)
            let tracker = VNTrackObjectRequest(detectedObjectObservation: seed)
            tracker.trackingLevel = .accurate
            let sequence = VNSequenceRequestHandler()
            try sequence.perform([tracker], on: previous.image)
            guard let initial = tracker.results?.first as? VNDetectedObjectObservation else { return nil }
            tracker.inputObservation = initial
            try sequence.perform([tracker], on: next.image)
            return tracker.results?.first as? VNDetectedObjectObservation
        }
    }
}
