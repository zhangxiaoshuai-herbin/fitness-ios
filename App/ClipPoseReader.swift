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

    init(asset: AVAsset, station: String) {
        generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 720, height: 720)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.08, preferredTimescale: 600)
        usesKnee = station == GymStation.rack.rawValue
    }

    func frame(_ seconds: Double) async throws -> PoseFrame {
        try Task.checkCancellation()
        let sample = try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600))
        return try autoreleasepool {
            let pose = VNDetectHumanBodyPoseRequest()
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
        let a = CGVector(dx: p[0].x-p[1].x, dy: p[0].y-p[1].y)
        let b = CGVector(dx: p[2].x-p[1].x, dy: p[2].y-p[1].y)
        let product = hypot(a.dx, a.dy)*hypot(b.dx, b.dy)
        guard product > 1 else { return nil }
        return (acos(max(-1, min(1, (a.dx*b.dx+a.dy*b.dy)/product)))*180 / .pi, score)
    }

    func analyze(seed: PoseFrame, index: Int, duration: Double,
                 progress: @escaping @Sendable (Double) async -> Void) async throws -> MotionReview {
        let started = ProcessInfo.processInfo.systemUptime
        let person = seed.people[index]
        var previous = seed.association
        var previousIndex = index
        guard previous.isDistinct(index) else { throw PoseSelectionError.overlappingPeople }
        let left = angle(person, side: .left, image: seed.image)
        let right = angle(person, side: .right, image: seed.image)
        let side: PoseSide = (left?.confidence ?? 0) >= (right?.confidence ?? 0) ? .left : .right
        let sequence = VNSequenceRequestHandler()
        let tracker = VNTrackObjectRequest(detectedObjectObservation: VNDetectedObjectObservation(boundingBox: person.box))
        tracker.trackingLevel = .accurate
        try sequence.perform([tracker], on: seed.image)
        var counter = MovementCycle()
        let initial = angle(person, side: side, image: seed.image)
        _ = counter.add(angle: initial?.angle, at: seed.time)
        var visible = initial == nil ? 0 : 1
        var samples = 1, end = seed.time, interrupted = false
        var cycles: [ObservedCycle] = []
        var requested = seed.time + 0.25
        while requested < duration - 0.12 {
            let next = try await frame(requested)
            try Task.checkCancellation()
            try sequence.perform([tracker], on: next.image)
            let association = next.association
            guard let tracked = tracker.results?.first as? VNDetectedObjectObservation, tracked.confidence >= 0.6,
                  let match = previous.successor(of: previousIndex, in: association, tracked: tracked.boundingBox)
            else { interrupted = true; break }
            tracker.inputObservation = tracked
            let target = next.people[match]
            previous = association
            previousIndex = match
            end = next.time
            samples += 1
            let value = angle(target, side: side, image: next.image)
            if value != nil { visible += 1 }
            if counter.add(angle: value?.angle, at: end), let cycle = counter.lastCompletion {
                cycles.append(cycle)
            }
            if samples.isMultiple(of: 4) { await progress(min(1, (end-seed.time)/max(0.25,duration-seed.time))) }
            requested += 0.25
        }
        return MotionReview(start: seed.time, end: end, completions: cycles.map(\.end),
                            visibleSamples: visible, samples: samples, interrupted: interrupted,
                            processingSeconds: ProcessInfo.processInfo.systemUptime - started, cycles: cycles)
    }
}
