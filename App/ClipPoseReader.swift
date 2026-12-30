import AVFoundation
import CoreGraphics
import Vision

struct PosePerson {
    struct Joint {
        let location: CGPoint
        let confidence: Float
    }

    let joints: [VNHumanBodyPoseObservation.JointName: Joint]
    let torso: TorsoLocation
    let box: CGRect
}

struct PoseInput {
    let image: CGImage
    private let toSource: CGAffineTransform
    private let sourceSize: CGSize

    let reflected: Bool

    init?(_ source: CGImage, rotating radians: CGFloat = 0, reflected: Bool = false) {
        self.reflected = reflected
        let rect = CGRect(x: 0, y: 0, width: source.width, height: source.height)
        sourceSize = rect.size
        guard radians != 0 || reflected else {
            image = source
            toSource = .identity
            return
        }
        var rotation = CGAffineTransform(rotationAngle: radians)
        if reflected { rotation = CGAffineTransform(scaleX: -1, y: 1).concatenating(rotation) }
        let bounds = rect.applying(rotation).integral
        rotation.tx = -bounds.minX
        rotation.ty = -bounds.minY
        guard let context = CGContext(data: nil, width: Int(bounds.width), height: Int(bounds.height),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.concatenate(rotation)
        context.draw(source, in: rect)
        guard let rotated = context.makeImage() else { return nil }
        image = rotated
        toSource = rotation.inverted()
    }

    func sourceLocation(of point: CGPoint) -> CGPoint? {
        if toSource.isIdentity { return point }
        let pixels = CGPoint(x: point.x * CGFloat(image.width), y: point.y * CGFloat(image.height)).applying(toSource)
        let location = CGPoint(x: pixels.x / sourceSize.width, y: pixels.y / sourceSize.height)
        return (0...1).contains(location.x) && (0...1).contains(location.y) ? location : nil
    }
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

/// A short app switch should not throw away a validated subject, decoded frames
/// or a partially observed repetition. Never write those in-memory frames to disk.
@MainActor
final class AnalysisActivity {
    private var pausedAt: Double?
    private var waiters: [UUID: CheckedContinuation<Void, Never>] = [:]
    private var pausedSeconds = 0.0
    var activeTime: Double { (pausedAt ?? ProcessInfo.processInfo.systemUptime) - pausedSeconds }
    private(set) var interruptions = 0
    var isPaused: Bool { pausedAt != nil }
    var hasWaiter: Bool { !waiters.isEmpty }

    func pause() {
        guard !isPaused else { return }
        pausedAt = ProcessInfo.processInfo.systemUptime
        interruptions += 1
    }

    func resume() {
        guard let start = pausedAt else { return }
        pausedSeconds += max(0, ProcessInfo.processInfo.systemUptime - start)
        pausedAt = nil
        let pending = waiters
        waiters.removeAll()
        for waiter in pending.values { waiter.resume() }
    }

    func checkpoint() async throws {
        try Task.checkCancellation()
        while isPaused {
            let id = UUID()
            await withTaskCancellationHandler {
                await withCheckedContinuation { continuation in
                    waiters[id] = continuation
                }
            } onCancel: {
                Task { @MainActor in self.waiters.removeValue(forKey: id)?.resume() }
            }
            try Task.checkCancellation()
        }
    }
}

struct ClipPoseReader {
    let generator: AVAssetImageGenerator
    #if DEBUG && targetEnvironment(simulator)
    private let simulatorSample: SimulatorPoseSample?
    #endif
    let batchSize: Int
    let streamFrames: Bool
    var activity: AnalysisActivity?
    var parallelTracking = true
    var prepareNextPose: Bool
    var parallelStationChecks = true

    func processingTime() async -> Double {
        if let activity { return await activity.activeTime }
        return ProcessInfo.processInfo.systemUptime
    }
    let usesKnee: Bool
    let usesBench: Bool
    let usesPulldown: Bool
    let usesPushup: Bool
    let usesLegPress: Bool

    private static func imageGenerator(for asset: AVAsset) -> AVAssetImageGenerator {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 720, height: 720)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.08, preferredTimescale: 600)
        return generator
    }

    // Prone-pose retries and stills use a separate generator so an extra seek
    // cannot interrupt the outstanding requests for the current video batch.
    func frameBatch() -> ClipFrameBatch {
        ClipFrameBatch(generator: Self.imageGenerator(for: generator.asset), size: batchSize, streaming: streamFrames)
    }

    init(asset: AVAsset, station: String, batchSize: Int? = nil, streamFrames: Bool = true) {
        generator = Self.imageGenerator(for: asset)
        #if DEBUG && targetEnvironment(simulator)
        simulatorSample = station == GymStation.rack.rawValue
            ? SimulatorPoseSample.forUITest(movie: (asset as? AVURLAsset)?.url) : nil
        #endif
        self.streamFrames = streamFrames
        // One second at 8 Hz. The ordered buffer is shared by the fixed crop and
        // full-frame trackers. The leg press has its own rotated pose checks.
        let batchDecode = GymStation(rawValue: station)?.usesBatchedFrames == true
        self.batchSize = batchSize ?? (batchDecode ? 8 : 1)
        usesBench = station == GymStation.bench.rawValue
        usesPulldown = station == GymStation.cable.rawValue
        let legPress = station == GymStation.legPress.rawValue
        usesLegPress = legPress
        parallelStationChecks = !legPress
        usesKnee = station == GymStation.rack.rawValue || station == GymStation.airSquat.rawValue || legPress
        usesPushup = station == GymStation.pushup.rawValue
        // Trial default for the shared squat reader. Two runs improved and
        // the third slowed down. See README before expanding to other stations.
        prepareNextPose = station == GymStation.rack.rawValue || station == GymStation.airSquat.rawValue
    }

    func frame(_ seconds: Double) async throws -> PoseFrame {
        try Task.checkCancellation()
        try await activity?.checkpoint()
        let sample = try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600))
        try await activity?.checkpoint()
        return try detectPose(image: sample.image, time: sample.actualTime.seconds)
    }

    func analyze(selection: ClipAnalysisSelection, duration: Double,
                 trace: ((String) -> Void)? = nil,
                 progress: @escaping @Sendable (Double) async -> Void) async throws -> MotionReview {
        guard let limit = selection.window.limit(duration: duration, frameTime: selection.frameTime)
        else { throw ClipSelectionLost() }
        let seed = try await frame(selection.requestedTime)
        guard let index = selection.selectedPerson(at: seed.time, in: seed.association) else {
            throw ClipSelectionLost()
        }
        var review = try await analyze(seed: seed, index: index, duration: limit, trace: trace, progress: progress)
        if selection.checkedSetup == true, selection.requestedEnd == nil, selection.resumeAfter == nil,
           selection.requestedTime > 0, selection.requestedTime <= 9,
           abs(review.start - selection.frameTime) <= 1.0 / 600 {
            review.checkedSetup = true
        }
        if selection.requestedEnd != nil || selection.requestedTime > 0 {
            review.requestedStart = selection.requestedTime
            review.requestedEnd = selection.requestedEnd
        }
        return review
    }

    func detectPose(image: CGImage, time: Double) throws -> PoseFrame {
        try Task.checkCancellation()
        #if DEBUG && targetEnvironment(simulator)
        let env = ProcessInfo.processInfo.environment
        if let simulatorSample {
            let rows = try simulatorSample.observations(at: time, width: image.width, height: image.height)
            var people = rows.compactMap(Self.person).sorted { $0.torso.center.x < $1.torso.center.x }
            if time >= 0.18, time < 0.30, env["FITNESS_UI_TEST_LANE_CHANGE"] == "1",
               people.count == 1, let person = people.first {
                // Adversarial test only: move the torso, leave the clothing unchanged.
                var center = person.torso.center
                center.x -= 0.08
                people[0] = PosePerson(joints: person.joints, torso: .init(center: center, span: person.torso.span),
                                       box: person.box.offsetBy(dx: -0.08, dy: 0))
            }
            return PoseFrame(image: image, people: people, time: time)
        }
        if usesBench, env["FITNESS_UI_TEST_LOCATE"] == "1",
           let token = env["FITNESS_UI_TEST_ID"], let id = UUID(uuidString: token),
           let url = (generator.asset as? AVURLAsset)?.url,
           Array(url.deletingLastPathComponent().pathComponents.suffix(3)) == ["FitnessUITests", id.uuidString, "Clips"] {
            let bystander = PosePerson(joints: [:], torso: TorsoLocation(center: CGPoint(x: 0.20, y: 0.66), span: 0.24),
                                        box: CGRect(x: 0.12, y: 0.53, width: 0.16, height: 0.26))
            let lifter = PosePerson(joints: [:], torso: TorsoLocation(center: CGPoint(x: 0.54, y: 0.41), span: 0.21),
                                    box: CGRect(x: 0.42, y: 0.32, width: 0.24, height: 0.18))
            return PoseFrame(image: image, people: time < 0.2 ? [bystander] : [bystander, lifter], time: time)
        }
        #endif
        return try autoreleasepool {
            guard let source = PoseInput(image) else { return PoseFrame(image: image, people: [], time: time) }
            var people = try Self.detectPeople(in: source)
            if usesLegPress {
                for reflected in [false, true] {
                    // Only retry an empty frame. Never replace a visible person
                    // with a better-scoring subject from a second view.
                    if reflected && !people.isEmpty { break }
                    let angles: [CGFloat] = reflected ? [0, -.pi / 4, .pi / 4] : [-.pi / 4, .pi / 4]
                    for radians in angles {
                        try Task.checkCancellation()
                        guard let rotated = PoseInput(image, rotating: radians, reflected: reflected) else { continue }
                        let reclined = try Self.detectPeople(in: rotated).filter { hasInclinedTorso($0, in: image) }
                        let previousView = people
                        for candidate in reclined {
                            let matching = previousView.indices.filter { i in
                                hasInclinedTorso(previousView[i], in: image) && sameTorso(previousView[i], candidate)
                            }
                            if let i = matching.first {
                                if matching.count == 1, legConfidence(candidate, in: image) > legConfidence(people[i], in: image) {
                                    people[i] = candidate
                                }
                            } else {
                                people.append(candidate)
                            }
                        }
                    }
                    // Rotation can hide a knee or ankle against the seat. Retry
                    // around the observed tilt only for a single unresolved
                    // reflected torso. Never combine joints across observations.
                    if reflected, people.count == 1, let person = people.first,
                       !hasLegPressSetup(person, image: image) {
                        for degrees: CGFloat in [-40, -50, -35, -55] {
                            try Task.checkCancellation()
                            guard let view = PoseInput(image, rotating: degrees * .pi / 180, reflected: true) else { continue }
                            let observed = try Self.detectPeople(in: view)
                            guard observed.count == 1, let pose = observed.first,
                                  sameTorso(person, pose), hasLegPressSetup(pose, image: image) else { continue }
                            people[0] = pose
                            break
                        }
                    }
                }
            }
            return PoseFrame(image: image, people: people.sorted { $0.torso.center.x < $1.torso.center.x }, time: time)
        }
    }

    // A reference photo already has an upright orientation. Reuse the movie's
    // detector and coordinate system without creating a movie or a file.
    static func trainingPortrait(_ image: CGImage, requireSolo: Bool = false) throws -> PoseFrame {
        try Task.checkCancellation()
        guard let input = PoseInput(image) else { throw ClipSelectionLost() }
        let people = try detectPeople(in: input, requireSolo: requireSolo).sorted { $0.torso.center.x < $1.torso.center.x }
        return PoseFrame(image: image, people: people, time: 0)
    }

    private static func detectPeople(in input: PoseInput, requireSolo: Bool = false) throws -> [PosePerson] {
        let pose = VNDetectHumanBodyPoseRequest()
        #if targetEnvironment(simulator)
        pose.usesCPUOnly = true
        #endif
        try VNImageRequestHandler(cgImage: input.image, options: [:]).perform([pose])
        // A partially visible second person can be dropped during joint
        // filtering. Veto a timed start before filtering that observation.
        if requireSolo && (pose.results?.count ?? 0) > 1 { throw ClipSelectionLost() }
        return (pose.results ?? []).compactMap { body -> PosePerson? in
            guard let points = try? body.recognizedPoints(.all) else { return nil }
            var joints = points.compactMapValues { point -> PosePerson.Joint? in
                guard let location = input.sourceLocation(of: point.location) else { return nil }
                return PosePerson.Joint(location: location, confidence: point.confidence)
            }
            if input.reflected {
                typealias Name = VNHumanBodyPoseObservation.JointName
                let sides: [(Name, Name)] = [(.leftEye,.rightEye), (.leftEar,.rightEar),
                    (.leftShoulder,.rightShoulder), (.leftElbow,.rightElbow), (.leftWrist,.rightWrist),
                    (.leftHip,.rightHip), (.leftKnee,.rightKnee), (.leftAnkle,.rightAnkle)]
                for (left, right) in sides {
                    let prior = joints[left]
                    joints[left] = joints[right]
                    joints[right] = prior
                }
            }
            return Self.person(joints)
        }
    }

    private static func person(_ joints: [VNHumanBodyPoseObservation.JointName: PosePerson.Joint]) -> PosePerson? {
        let core: [VNHumanBodyPoseObservation.JointName] = [.leftShoulder, .rightShoulder, .leftHip, .rightHip]
        let anchors = core.compactMap { joints[$0] }.filter { $0.confidence >= 0.35 }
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
        return PosePerson(joints: joints, torso: TorsoLocation(center: center, span: size), box: box)
    }

    private func hasInclinedTorso(_ person: PosePerson, in image: CGImage) -> Bool {
        let sides: [(VNHumanBodyPoseObservation.JointName, VNHumanBodyPoseObservation.JointName)] =
            [(.leftShoulder, .leftHip), (.rightShoulder, .rightHip)]
        return sides.contains { shoulder, hip in
            guard let upper = person.joints[shoulder], let lower = person.joints[hip],
                  min(upper.confidence, lower.confidence) >= 0.35 else { return false }
            let dx = abs(upper.location.x - lower.location.x) * CGFloat(image.width)
            let dy = (upper.location.y - lower.location.y) * CGFloat(image.height)
            return dy > 0 && dx >= dy * 0.33 && dx <= dy * 3
        }
    }

    // Vision uses the lower left origin. Feet must be higher than the hip
    // and extend away from the seat on either side of the picture.
    // A station name (especially on imports) cannot establish this geometry.
    func hasLegPressSetup(_ person: PosePerson, image: CGImage) -> Bool {
        let chains: [[VNHumanBodyPoseObservation.JointName]] = [
            [.leftShoulder, .leftHip, .leftKnee, .leftAnkle],
            [.rightShoulder, .rightHip, .rightKnee, .rightAnkle]
        ]
        return chains.contains { chain in
            let joints = chain.compactMap { person.joints[$0] }
            guard joints.count == 4, joints[0].confidence >= 0.35,
                  joints.dropFirst().allSatisfy({ $0.confidence >= 0.4 }),
                  joints.allSatisfy({ Self.insideFrame($0.location) }) else { return false }
            let p = joints.map { CGPoint(x: $0.location.x * CGFloat(image.width),
                                         y: $0.location.y * CGFloat(image.height)) }
            return Self.legPressStart(shoulder: p[0], hip: p[1], knee: p[2], ankle: p[3])
        }
    }

    // The hip sets one direction for the whole limb. Taking the absolute
    // value of each joint separately would accept a crossed or folded leg.
    static func legPressStart(shoulder: CGPoint, hip: CGPoint, knee: CGPoint, ankle: CGPoint) -> Bool {
        let lean = hip.x - shoulder.x, rise = shoulder.y - hip.y
        let forward: CGFloat = lean < 0 ? -1 : 1
        let torso = hypot(lean, rise)
        guard rise > 0, abs(lean) >= 0.33 * rise, abs(lean) <= 3 * rise,
              (ankle.x - hip.x) * forward > 0.35 * torso, ankle.y - hip.y > 0.25 * torso,
              knee.y > hip.y, (knee.x - hip.x) * forward > 0,
              let angle = JointGeometry.angle(from: hip, through: knee, to: ankle) else { return false }
        return angle >= 125
    }

    static func insideFrame(_ point: CGPoint) -> Bool {
        point.x.isFinite && point.y.isFinite && (0...1).contains(point.x) && (0...1).contains(point.y)
    }

    private func sameTorso(_ first: PosePerson, _ second: PosePerson) -> Bool {
        let dx = first.torso.center.x - second.torso.center.x
        let dy = first.torso.center.y - second.torso.center.y
        let shared = first.box.intersection(second.box)
        return hypot(dx, dy) <= 0.045 && !shared.isEmpty &&
            shared.width * shared.height >= 0.55 * min(first.box.width * first.box.height, second.box.width * second.box.height)
    }

    private func legConfidence(_ person: PosePerson, in image: CGImage) -> Double {
        max(angle(person, side: .left, image: image)?.score ?? 0,
            angle(person, side: .right, image: image)?.score ?? 0)
    }

    func angle(_ person: PosePerson, side: PoseSide, image: CGImage) -> LimbSample? {
        Self.limb(person, side: side, image: image, usesKnee: usesKnee, usesPushup: usesPushup)
    }

    static func limb(_ person: PosePerson, side: PoseSide, image: CGImage,
                     usesKnee: Bool, usesPushup: Bool) -> LimbSample? {
        let joints: [VNHumanBodyPoseObservation.JointName]
        switch (usesKnee, side) {
        case (true, .left): joints = [.leftHip, .leftKnee, .leftAnkle]
        case (true, .right): joints = [.rightHip, .rightKnee, .rightAnkle]
        case (false, .left): joints = [.leftShoulder, .leftElbow, .leftWrist]
        case (false, .right): joints = [.rightShoulder, .rightElbow, .rightWrist]
        }
        let points = joints.compactMap { person.joints[$0] }
        guard points.count == 3, let score = points.map(\.confidence).min(), score >= 0.4 else { return nil }
        let p = points.map { CGPoint(x: $0.location.x * CGFloat(image.width), y: $0.location.y * CGFloat(image.height)) }
        if usesPushup {
            let ankle = side == .left ? VNHumanBodyPoseObservation.JointName.leftAnkle : .rightAnkle
            guard let foot = person.joints[ankle], foot.confidence >= 0.3 else { return nil }
            let span = abs(foot.location.x * CGFloat(image.width) - p[0].x)
            let rise = abs(foot.location.y * CGFloat(image.height) - p[0].y)
            guard span >= CGFloat(image.width) * 0.18, span >= rise * 1.15 else { return nil }
        }
        guard let degrees = JointGeometry.angle(from: p[0], through: p[1], to: p[2]) else { return nil }
        return LimbSample(angle: degrees, score: Double(score), points: points.map { CGPoint(x: $0.location.x, y: 1 - $0.location.y) })
    }

    func analyze(seed: PoseFrame, index: Int, duration: Double,
                 trace: ((String) -> Void)? = nil,
                 progress: @escaping @Sendable (Double) async -> Void) async throws -> MotionReview {
        let started = await processingTime()
        guard seed.people.indices.contains(index) else { throw PoseSelectionError.overlappingPeople }
        let person = seed.people[index]
        var previous = seed
        var previousIndex = index
        guard seed.association.isDistinct(index) else { throw PoseSelectionError.overlappingPeople }
        if usesLegPress && !hasLegPressSetup(person, image: seed.image) { throw ClipSelectionLost() }
        if usesBench || usesPulldown || usesLegPress {
            return try await analyzeFixedStation(seed: seed, index: index, duration: duration, trace: trace, progress: progress)
        }
        var identity = TrainingAppearance.ClipContinuity(person: person, image: seed.image)
        var movement = BilateralMovementTrack()
        var sideView = SideViewTrack(pushup: usesPushup)
        sideView.add(person, width: seed.image.width, height: seed.image.height, at: seed.time)
        movement.add(left: angle(person, side: .left, image: seed.image),
                     right: angle(person, side: .right, image: seed.image), at: seed.time)
        var samples = 1, end = seed.time
        var stopReason: TrackingStop?
        let interval = ClipFrameBatch.interval
        var frames = frameBatch()
        // Decoding has one owner. Speculation is limited to a single upright
        // pose request, never a tracking decision, sample or progress event.
        var ahead: Result<ClipFrameBatch.Frame?, Error>?
        var pendingPose: Task<PoseFrame, Error>?
        defer { pendingPose?.cancel(); frames.cancel() }
        var requested = seed.time + interval
        while requested < duration - 0.05 {
            try Task.checkCancellation()
            try await activity?.checkpoint()
            let prepared = pendingPose
            pendingPose = nil
            defer { prepared?.cancel() }
            let image: ClipFrameBatch.Frame?
            if let result = ahead {
                ahead = nil
                image = try result.get()
            } else {
                image = try await frames.image(at: requested, before: duration - 0.05)
            }
            guard let decoded = image else {
                stopReason = .frameGap
                break
            }
            let continuity = FrameContinuity.check(previous: previous.time, requested: requested, actual: decoded.actualTime.seconds)
            if continuity == .gap { stopReason = .frameGap; break }
            // A tolerance on the decoder may return a later presentation timestamp.
            guard decoded.actualTime.seconds < duration else { break }
            if continuity == .repeated { requested += interval; continue }
            try await activity?.checkpoint()
            var frameRequest = requested
            let prior = previous, priorIndex = previousIndex
            let nextRequest = requested + interval
            async let decision = followPerson(from: prior, index: priorIndex, image: decoded.image,
                                             time: decoded.actualTime.seconds, prepared: prepared)
            if prepareNextPose && parallelTracking && streamFrames && batchSize > 1 && nextRequest < duration - 0.05 {
                // An error at t+1 must not hide an earlier interruption at t.
                // The retry path for prone poses uses a different generator.
                do {
                    let future = try await frames.image(at: nextRequest, before: duration - 0.05)
                    ahead = .success(future)
                    if let future, future.actualTime.seconds < duration,
                       future.actualTime.seconds > decoded.actualTime.seconds,
                       !Task.isCancelled, await activity?.isPaused != true {
                        pendingPose = Task {
                            try Task.checkCancellation()
                            return try detectPose(image: future.image, time: future.actualTime.seconds)
                        }
                    }
                } catch {
                    ahead = .failure(error)
                }
            }
            var (next, follow) = try await decision
            try Task.checkCancellation()
            try await activity?.checkpoint()
            if usesPushup, follow.index == nil, previous.people.count == 1,
               next.people.count <= 1, requested + 0.045 < duration - 0.05 {
                // The prone torso can disappear or shrink to two shoulder points
                // for one decode. Check the next frame without bypassing identity.
                do {
                    frameRequest = requested + 0.045
                    next = try await frame(frameRequest)
                } catch let error as AVError where error.code == .noImageAtTime {
                    try Task.checkCancellation()
                    stopReason = .frameGap
                    break
                }
                if FrameContinuity.check(previous: previous.time, requested: requested + 0.045, actual: next.time) == .gap {
                    stopReason = .frameGap
                    break
                }
                guard next.time < duration else { break }
                if next.time > previous.time {
                    let optical = try Self.trackingObservation(previous.image, box: previous.people[previousIndex].box,
                                                               current: next.image)
                    follow = match(from: previous, index: previousIndex, to: next, optical: optical)
                }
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
            // A positive tracking match is still unsafe if a different
            // wearer has stepped into the same spot. Never add this sample
            // (or retry past it) before the user can check the interruption.
            if identity.conflicts(from: previous, selected: previousIndex, to: next, candidate: match) {
                stopReason = .uncertainMatch
                break
            }
            let target = next.people[match]
            previous = next
            previousIndex = match
            end = next.time
            samples += 1
            sideView.add(target, width: next.image.width, height: next.image.height, at: end)
            movement.add(left: angle(target, side: .left, image: next.image),
                         right: angle(target, side: .right, image: next.image), at: end, requestedTime: frameRequest)
            if samples.isMultiple(of: 4) { await progress(min(1, (end-seed.time)/max(interval,duration-seed.time))) }
        }
        let finished = await processingTime()
        var review = movement.review(start: seed.time, end: end, samples: samples, stop: stopReason,
                               processingSeconds: max(0, finished - started), usesKnee: usesKnee)
        if usesPushup || usesKnee { review.sideViewCue = sideView.firstCue(in: review) }
        return review
    }

    private struct OpticalMatch: Sendable {
        let boundingBox: CGRect
        let confidence: Float
    }
    private typealias Follow = (index: Int?, optical: OpticalMatch?)

    // Both requests use immutable images. Join them before choosing a person or
    // advancing to another timestamp. A retry still starts from the confirmed frame.
    private func followPerson(from previous: PoseFrame, index: Int, image: CGImage, time: Double,
                              prepared: Task<PoseFrame, Error>?)
        async throws -> (PoseFrame, Follow) {
        let prior = previous.image, box = previous.people[index].box
        let next: PoseFrame
        let optical: OpticalMatch?
        if parallelTracking {
            async let prediction = Self.trackingObservation(prior, box: box, current: image)
            if let prepared {
                next = try await withTaskCancellationHandler {
                    try await prepared.value
                } onCancel: {
                    prepared.cancel()
                }
            } else {
                next = try detectPose(image: image, time: time)
            }
            optical = try await prediction
        } else {
            next = try detectPose(image: image, time: time)
            optical = try Self.trackingObservation(prior, box: box, current: image)
        }
        try Task.checkCancellation()
        return (next, match(from: previous, index: index, to: next, optical: optical))
    }

    private func match(from previous: PoseFrame, index: Int, to next: PoseFrame, optical: OpticalMatch?) -> Follow {
        guard next.time > previous.time else { return (nil, nil) }
        guard let optical, optical.confidence >= 0.6 else { return (nil, optical) }
        return (previous.association.successor(of: index, in: next.association, tracked: optical.boundingBox), optical)
    }

    // Start each optical match on the last torso confirmed by both Vision requests.
    // Carrying the optical rectangle indefinitely lets it drift onto stationary equipment.
    private static func trackingObservation(_ prior: CGImage, box: CGRect, current: CGImage) throws -> OpticalMatch? {
        try Task.checkCancellation()
        return try autoreleasepool {
            let seed = VNDetectedObjectObservation(boundingBox: box)
            let tracker = VNTrackObjectRequest(detectedObjectObservation: seed)
            tracker.trackingLevel = .accurate
            let sequence = VNSequenceRequestHandler()
            try sequence.perform([tracker], on: prior)
            guard let initial = tracker.results?.first as? VNDetectedObjectObservation else { return nil }
            try Task.checkCancellation()
            tracker.inputObservation = initial
            try sequence.perform([tracker], on: current)
            guard let result = tracker.results?.first as? VNDetectedObjectObservation else { return nil }
            return OpticalMatch(boundingBox: result.boundingBox, confidence: result.confidence)
        }
    }
}

/// Decode nearby timestamps together. The buffer only retains the current batch,
/// and the caller still receives the exact request order and actual frame times.
struct ClipFrameBatch {
    typealias Frame = (image: CGImage, actualTime: CMTime)
    static let interval = RepTempo.sampleInterval
    let generator: AVAssetImageGenerator
    let size: Int
    private let streaming: Bool
    private var iterator: AVAssetImageGenerator.Images?
    private var results: [CMTimeValue: Frame] = [:]
    private var lastRequestedTick: CMTimeValue?

    init(generator: AVAssetImageGenerator, size: Int, streaming: Bool) {
        self.generator = generator
        self.size = size
        self.streaming = streaming
    }

    mutating func cancel() {
        if iterator != nil { generator.cancelAllCGImageGeneration() }
        iterator = nil
        results.removeAll()
    }

    mutating func image(at seconds: Double, before end: Double) async throws -> Frame? {
        try Task.checkCancellation()
        let requested = CMTime(seconds: seconds, preferredTimescale: 600)
        if size > 1 && (lastRequestedTick.map { requested.value > $0 } ?? true) {
            let times = (0..<size).map { seconds + Double($0) * Self.interval }
                .prefix(while: { $0 < end })
                .map { CMTime(seconds: $0, preferredTimescale: 600) }
            lastRequestedTick = times.last?.value
            results.removeAll(keepingCapacity: true)
            iterator = generator.images(for: times).makeAsyncIterator()
        }
        if let cached = results.removeValue(forKey: requested.value) { return cached }
        // AVFoundation can finish out of order. Hand off only the requested
        // timestamp and keep any later responses in this bounded batch.
        while let result = await iterator?.next() {
            try Task.checkCancellation()
            if case let .success(at, image, actual) = result {
                let key = CMTimeConvertScale(at, timescale: 600, method: .default).value
                if streaming && key == requested.value { return (image, actual) }
                results[key] = (image, actual)
            }
        }
        iterator = nil
        try Task.checkCancellation()
        if let cached = results.removeValue(forKey: requested.value) { return cached }
        // Some sparse or unusual timelines fail to decode a frame in a batch.
        // Preserve the single-request behavior for that timestamp.
        do {
            return try await generator.image(at: requested)
        } catch let error as AVError where error.code == .noImageAtTime {
            try Task.checkCancellation()
            return nil
        }
    }
}

extension BendFrame {
    func still(from url: URL) async throws -> CGImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 720, height: 720)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.08, preferredTimescale: 600)
        // Replay the same decoder request first. Movie edits can place a presentation
        // time between ticks, so independently check the returned frame before drawing.
        for candidate in [requestedTime, time, max(0, time - 0.005)].compactMap({ $0 }) {
            try Task.checkCancellation()
            let seek = CMTime(seconds: candidate, preferredTimescale: 600)
            if let sample = try? await generator.image(at: seek), abs(sample.actualTime.seconds - time) < 0.002 {
                return sample.image
            }
        }
        return nil
    }
}
