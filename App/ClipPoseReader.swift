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
struct ClipSelectionLost: Error {}

struct ClipPoseReader {
    let generator: AVAssetImageGenerator
    let batchSize: Int
    let usesKnee: Bool
    let usesBench: Bool
    let usesPulldown: Bool
    let usesPushup: Bool

    init(asset: AVAsset, station: String, batchSize: Int? = nil) {
        generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 720, height: 720)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.08, preferredTimescale: 600)
        self.batchSize = batchSize ?? (station == GymStation.pushup.rawValue ? 8 : 1)
        usesBench = station == GymStation.bench.rawValue
        usesPulldown = station == GymStation.cable.rawValue
        usesKnee = station == GymStation.rack.rawValue || station == GymStation.legPress.rawValue
        usesPushup = station == GymStation.pushup.rawValue
    }

    func frame(_ seconds: Double) async throws -> PoseFrame {
        try Task.checkCancellation()
        let sample = try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600))
        return try detectPose(image: sample.image, time: sample.actualTime.seconds)
    }

    func analyze(selection: ClipAnalysisSelection, duration: Double,
                 trace: ((String) -> Void)? = nil,
                 progress: @escaping @Sendable (Double) async -> Void) async throws -> MotionReview {
        guard duration.isFinite, selection.requestedTime >= 0,
              selection.requestedTime < duration else { throw ClipSelectionLost() }
        let seed = try await frame(selection.requestedTime)
        guard let index = selection.selectedPerson(at: seed.time, in: seed.association) else {
            throw ClipSelectionLost()
        }
        return try await analyze(seed: seed, index: index, duration: duration, trace: trace, progress: progress)
    }

    private func detectPose(image: CGImage, time: Double) throws -> PoseFrame {
        try Task.checkCancellation()
        return try autoreleasepool {
            let pose = VNDetectHumanBodyPoseRequest()
            #if targetEnvironment(simulator)
            pose.usesCPUOnly = true
            #endif
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([pose])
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
            return PoseFrame(image: image, people: people, time: time)
        }
    }

    func angle(_ person: PosePerson, side: PoseSide, image: CGImage) -> (angle: Double, score: Double)? {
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
        if usesPushup {
            let ankle = side == .left ? VNHumanBodyPoseObservation.JointName.leftAnkle : .rightAnkle
            guard let foot = try? person.body.recognizedPoint(ankle), foot.confidence >= 0.3 else { return nil }
            let span = abs(foot.location.x * CGFloat(image.width) - p[0].x)
            let rise = abs(foot.location.y * CGFloat(image.height) - p[0].y)
            guard span >= CGFloat(image.width) * 0.18, span >= rise * 1.15 else { return nil }
        }
        guard let degrees = JointGeometry.angle(from: p[0], through: p[1], to: p[2]) else { return nil }
        return (degrees, Double(score))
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
        if usesBench || usesPulldown {
            return try await analyzeFixedStation(seed: seed, index: index, duration: duration, trace: trace, progress: progress)
        }
        var movement = BilateralMovementTrack()
        movement.add(left: angle(person, side: .left, image: seed.image),
                     right: angle(person, side: .right, image: seed.image), at: seed.time)
        var samples = 1, end = seed.time
        var stopReason: TrackingStop?
        let interval = ClipFrameBatch.interval
        var frames = ClipFrameBatch(generator: generator, size: batchSize)
        var requested = seed.time + interval
        while requested < duration - 0.05 {
            let decoded = try await frames.image(at: requested, before: duration - 0.05)
            var next = try detectPose(image: decoded.image, time: decoded.actualTime.seconds)
            var follow = try match(from: previous, index: previousIndex, to: next)
            if usesPushup, follow.index == nil, previous.people.count == 1,
               next.people.count <= 1, requested + 0.045 < duration - 0.05 {
                // The prone torso can disappear or shrink to two shoulder points
                // for one decode. Check the next frame without bypassing identity.
                next = try await frame(requested + 0.045)
                follow = try match(from: previous, index: previousIndex, to: next)
            }
            requested += interval
            try Task.checkCancellation()
            guard next.time > previous.time else { continue }
            let tracked = follow.optical, match = follow.index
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
            movement.add(left: angle(target, side: .left, image: next.image),
                         right: angle(target, side: .right, image: next.image), at: end)
            if samples.isMultiple(of: 4) { await progress(min(1, (end-seed.time)/max(interval,duration-seed.time))) }
        }
        return movement.review(start: seed.time, end: end, samples: samples, stop: stopReason,
                               processingSeconds: ProcessInfo.processInfo.systemUptime - started, usesKnee: usesKnee)
    }

    private func match(from previous: PoseFrame, index: Int, to next: PoseFrame) throws
        -> (index: Int?, optical: VNDetectedObjectObservation?) {
        guard next.time > previous.time else { return (nil, nil) }
        let optical = try trackingObservation(from: previous, index: index, to: next)
        guard let optical, optical.confidence >= 0.6 else { return (nil, optical) }
        return (previous.association.successor(of: index, in: next.association, tracked: optical.boundingBox), optical)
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

/// Decode nearby timestamps together. The buffer only retains the current batch,
/// and the caller still receives the exact request order and actual frame times.
struct ClipFrameBatch {
    typealias Frame = (image: CGImage, actualTime: CMTime)
    static let interval = 0.125
    let generator: AVAssetImageGenerator
    let size: Int
    private var results: [CMTimeValue: Frame] = [:]
    private var lastRequestedTick: CMTimeValue?

    init(generator: AVAssetImageGenerator, size: Int) {
        self.generator = generator
        self.size = size
    }

    mutating func image(at seconds: Double, before end: Double) async throws -> Frame {
        try Task.checkCancellation()
        let requested = CMTime(seconds: seconds, preferredTimescale: 600)
        if size > 1 && (lastRequestedTick.map { requested.value > $0 } ?? true) {
            let times = (0..<size).map { seconds + Double($0) * Self.interval }
                .prefix(while: { $0 < end })
                .map { CMTime(seconds: $0, preferredTimescale: 600) }
            lastRequestedTick = times.last?.value
            results.removeAll(keepingCapacity: true)
            for await result in generator.images(for: times) {
                if Task.isCancelled {
                    generator.cancelAllCGImageGeneration()
                    throw CancellationError()
                }
                if case let .success(at, image, actual) = result {
                    results[CMTimeConvertScale(at, timescale: 600, method: .default).value] = (image, actual)
                }
            }
        }
        try Task.checkCancellation()
        if let cached = results.removeValue(forKey: requested.value) { return cached }
        // Some sparse or unusual timelines fail to decode a frame in a batch.
        // Preserve the single-request behavior for that timestamp.
        return try await generator.image(at: requested)
    }
}
