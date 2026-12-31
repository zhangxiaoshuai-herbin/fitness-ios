import AVFoundation
import CoreML
import Vision

/// The crop stays fixed around the selected lifter at the station. The pose
/// network never chooses a new person or follows the most active region.
struct StationCrop {
    let rect: CGRect // source pixels, top-left origin
    private let rotation: CGFloat

    init(person: PosePerson, image: CGImage, pulldown: Bool, legPress: Bool) {
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let extent = max(person.box.width * w, person.box.height * h)
        var tilt: CGFloat = 0
        var height = min(h * 1.5, max(h * 0.30, extent * 5.6))
        var center = CGPoint(x: person.torso.center.x * w, y: (1 - person.torso.center.y) * h)
        if legPress {
            // Present the reclined torso upright to the pose model. Fix this transform at selection.
            let sides: [(VNHumanBodyPoseObservation.JointName, VNHumanBodyPoseObservation.JointName)] =
                [(.leftShoulder, .leftHip), (.rightShoulder, .rightHip)]
            var confidence: Float = 0.35
            for (upper, lower) in sides {
                guard let shoulder = person.joints[upper], let hip = person.joints[lower] else { continue }
                let score = min(shoulder.confidence, hip.confidence)
                let rise = (shoulder.location.y - hip.location.y) * h
                guard score >= confidence, rise > 0 else { continue }
                tilt = max(-.pi/3, min(.pi/3, atan2((shoulder.location.x-hip.location.x)*w, rise)))
                confidence = score
            }
            let names = legJointNames.flatMap { $0 } + [.leftShoulder, .rightShoulder]
            let points = names.compactMap { person.joints[$0] }.filter { $0.confidence >= 0.4 }
            let xs = points.map { $0.location.x * w }, ys = points.map { (1 - $0.location.y) * h }
            if let x0 = xs.min(), let x1 = xs.max(), let y0 = ys.min(), let y1 = ys.max() {
                center = CGPoint(x: (x0+x1)/2, y: (y0+y1)/2)
                height = min(h * 1.75, max(h * 0.6, (x1-x0) / 0.75 * 1.6, (y1-y0) * 1.7))
            }
        } else if pulldown {
            // A seated person's hips can be below frame. Size the fixed crop
            // from the arms selected by the user, including a bent starting arm.
            var shoulders: [CGPoint] = [], reach: CGFloat = 0
            for arm in armJointNames {
                let points = arm.compactMap { name -> CGPoint? in
                    guard let p = person.joints[name], p.confidence >= 0.4 else { return nil }
                    return CGPoint(x: p.location.x * w, y: (1-p.location.y) * h)
                }
                if points.count == 3 {
                    shoulders.append(points[0])
                    let length = hypot(points[1].x-points[0].x, points[1].y-points[0].y)
                        + hypot(points[2].x-points[1].x, points[2].y-points[1].y)
                    reach = max(reach, length)
                }
            }
            if !shoulders.isEmpty {
                height = min(h * 1.55, max(h * 0.4, extent * 3.5, reach * 2.45))
                center = CGPoint(x: shoulders.map(\.x).reduce(0,+)/CGFloat(shoulders.count),
                                 y: shoulders.map(\.y).reduce(0,+)/CGFloat(shoulders.count) - reach*0.11)
            }
        }
        let size = CGSize(width: height * 0.75, height: height)
        rotation = tilt
        rect = CGRect(x: center.x - size.width/2, y: center.y - size.height/2, width: size.width, height: size.height)
    }

    private init(rect: CGRect, rotation: CGFloat) { self.rect = rect; self.rotation = rotation }

    var seatOnRight: Bool { rotation > 0 }
    var unrotated: Self { StationCrop(rect: rect, rotation: 0) }
    var intermediateTilts: [Self] {
        guard abs(rotation) >= 0.1 else { return [] }
        let tilt = min(abs(rotation) * 0.65, 26 * CGFloat.pi / 180)
        let signed = rotation < 0 ? -tilt : tilt
        return [1.0, 1.15, 1.25].map { StationCrop(rect: rect, rotation: signed * CGFloat($0)) }
    }

    func expandedForClippedJoints() -> Self {
        StationCrop(rect: rect.insetBy(dx: -0.225 * rect.width, dy: -0.225 * rect.height), rotation: rotation)
    }

    func pixels(_ image: CGImage) throws -> [UInt8] {
        let scale = 256 / rect.height
        var rgba = [UInt8](repeating: 0, count: 192 * 256 * 4)
        try rgba.withUnsafeMutableBytes { data in
            guard let ctx = CGContext(data: data.baseAddress, width: 192, height: 256, bitsPerComponent: 8,
                                      bytesPerRow: 192*4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
            else { throw CocoaError(.coderInvalidValue) }
            ctx.interpolationQuality = .low
            if rotation != 0 {
                ctx.translateBy(x: 96, y: 128)
                ctx.rotate(by: rotation)
                ctx.translateBy(x: -96, y: -128)
            }
            ctx.draw(image, in: CGRect(x: -rect.minX * scale, y: 256 + (rect.minY - CGFloat(image.height)) * scale,
                                       width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale))
        }
        return rgba
    }

    func originalPoint(_ point: CGPoint) -> CGPoint {
        let dx = point.x-96, dy = point.y-128
        return CGPoint(x: 96 + cos(rotation)*dx - sin(rotation)*dy, y: 128 + sin(rotation)*dx + cos(rotation)*dy)
    }

    func normalized(_ point: CGPoint, image: CGImage) -> CGPoint {
        let original = originalPoint(point)
        return CGPoint(x: (rect.minX + original.x * rect.width/192) / CGFloat(image.width),
                       y: 1 - (rect.minY + original.y * rect.height/256) / CGFloat(image.height))
    }
}

private let armJointNames: [[VNHumanBodyPoseObservation.JointName]] = [
    [.leftShoulder, .leftElbow, .leftWrist], [.rightShoulder, .rightElbow, .rightWrist]
]

private let legJointNames: [[VNHumanBodyPoseObservation.JointName]] = [
    [.leftHip, .leftKnee, .leftAnkle], [.rightHip, .rightKnee, .rightAnkle]
]

struct StationJoint {
    let point: CGPoint
    let score: Double
}

struct StationPose {
    let joints: [StationJoint]

    // The fixed bench model sees shoulders to the right of the pelvis.
    // Infer the direction once from the selected upper body, never by
    // screen position or by whichever person moves during the set.
    var benchHeadOnLeft: Bool {
        let offsets = [5, 6].compactMap { i -> CGFloat? in
            guard min(joints[i].score, joints[i+6].score) >= 0.35 else { return nil }
            return joints[i].point.x - joints[i+6].point.x
        }
        return !offsets.isEmpty && offsets.allSatisfy { $0 < -6 }
    }

    var strongestLeg: Double {
        max(angle(left: true, leg: true)?.score ?? 0, angle(left: false, leg: true)?.score ?? 0)
    }

    func sameTorso(as other: Self) -> Bool {
        (0...1).contains { side in
            [5+side,11+side].allSatisfy { i in
                let a = joints[i], b = other.joints[i]
                return min(a.score, b.score) >= 0.2 && hypot(a.point.x-b.point.x, a.point.y-b.point.y) <= 16
            }
        }
    }

    /// If the thighs hide both hips in the original view, a second angle may
    /// only recover the same lifter. Do not carry over the previous leg angle.
    func shouldersMatch(_ other: Self, limit: CGFloat = 12) -> Bool {
        [5, 6].allSatisfy { i in
            let a = joints[i], b = other.joints[i]
            return min(a.score, b.score) >= 0.35 && hypot(a.point.x-b.point.x, a.point.y-b.point.y) <= limit
        }
    }

    func recoveredLegPressCenter(fixed: Self, previous: Self, seed: Self) -> CGPoint? {
        guard fixed.shouldersMatch(previous), shouldersMatch(fixed),
              sameTorso(as: previous), sameTorso(as: fixed), strongestLeg >= 0.35 else { return nil }
        if !shouldersMatch(previous) {
            // A far shoulder may shift once between frames and again in
            // the rotated estimate. Require both shifts to be small, the
            // shoulder midpoint to stay put, and a clear current limb.
            // Split the ordinary 12-pixel squared displacement budget
            // equally between the temporal and projection comparisons.
            let perView = CGFloat(12) / CGFloat(2).squareRoot()
            guard fixed.shouldersMatch(previous, limit: perView), shouldersMatch(fixed, limit: perView),
                  shoulderCenterDistance(to: previous) <= 8, strongestLeg >= 0.40 else { return nil }
        }
        return torso(lockedTo: seed, previous: previous, legPress: true)
    }

    // Compare the fixed view to the fixed seed. A rotated shoulder
    // estimate may drift when the near shoulder hides the far one.
    private func shoulderCenterDistance(to other: Self) -> CGFloat {
        let a = joints[5].point, b = joints[6].point
        let c = other.joints[5].point, d = other.joints[6].point
        return hypot(a.x + b.x - c.x - d.x, a.y + b.y - c.y - d.y) / 2
    }

    // A short knee dropout is not a lost identity if this frame still
    // agrees on both shoulders and the pelvis. This path contributes NO
    // angle to the counter. Appearance and bystander checks still run.
    func identityOnlyCenter(fixed: Self, previous: Self, seed: Self, gap: Double) -> CGPoint? {
        guard gap > 0, gap <= 0.25, fixed.shouldersMatch(previous),
              shouldersMatch(previous), shouldersMatch(fixed),
              sameTorso(as: previous), sameTorso(as: fixed),
              fixed.shoulderCenterDistance(to: seed) <= 22,
              [11, 12].allSatisfy({ i in
                  let hip = joints[i], prior = previous.joints[i], other = fixed.joints[i]
                  return min(hip.score, prior.score, other.score) >= 0.2 &&
                      hypot(other.point.x - prior.point.x, other.point.y - prior.point.y) <= 12 &&
                      hypot(hip.point.x - other.point.x, hip.point.y - other.point.y) <= 12
              }) else { return nil }
        return torso(lockedTo: seed, previous: previous, legPress: true)
    }

    // A torso-only recovery cannot supply an angle. Independently verify
    // a visible limb in the fixed frame against a second projection of
    // that very frame. Require agreement of every joint on the same side.
    func corroboratesLeg(of fixed: Self, left: Bool) -> Bool {
        guard let original = fixed.angle(left: left, leg: true),
              let check = angle(left: left, leg: true),
              abs(original.angle - check.angle) <= 12 else { return false }
        let first = left ? 11 : 12
        return [first, first + 2, first + 4].allSatisfy { i in
            let p = fixed.joints[i].point, q = joints[i].point
            return hypot(p.x - q.x, p.y - q.y) <= 12
        }
    }

    func matchesSelectedLimb(_ person: PosePerson, crop: StationCrop, image: CGImage, leg: Bool) -> Bool {
        let first = leg ? 11 : 5
        for (side, names) in (leg ? legJointNames : armJointNames).enumerated() {
            let matches = zip(names, [first+side,first+2+side,first+4+side]).map { name, i -> Bool in
                guard joints[i].score >= 0.35, let p = person.joints[name],
                      p.confidence >= 0.4 else { return false }
                let q = crop.normalized(joints[i].point, image: image)
                return hypot((q.x-p.location.x)*CGFloat(image.width), (q.y-p.location.y)*CGFloat(image.height))
                    <= crop.rect.height * 0.10
            }
            if matches[0] && (matches[1] || matches[2]) { return true }
        }
        return false
    }

    var touchesCropEdge: Bool {
        joints.contains { joint in
            joint.score >= 0.35 && (joint.point.x < 8 || joint.point.x > 184 || joint.point.y < 10 || joint.point.y > 246)
        }
    }

    func torso(lockedTo seed: StationPose?, previous: StationPose?, legPress: Bool) -> CGPoint? {
        let core = [5, 6, 11, 12].map { joints[$0] }
        let clear = core.filter { $0.score >= 0.35 }.count >= 3 && core.allSatisfy { $0.score >= 0.17 }
        if !clear {
            // A lowered bar can obscure one shoulder. Both hips must still be
            // confidently on the originally selected bench at the same position.
            guard let seed else { return nil }
            let hipsStillVisible = max(joints[5].score, joints[6].score) >= 0.27 &&
                  [11, 12].allSatisfy { i in
                      let hip = joints[i], original = seed.joints[i]
                      return hip.score >= 0.4 && original.score >= 0.4 &&
                          hypot(hip.point.x - original.point.x, hip.point.y - original.point.y) < 16
                  }
            // At the bottom of a leg press, the knees can overlap the hips.
            // Require both shoulders to continue from the preceding accepted pose. The seat and
            // shirt are independently checked against the original selection on every frame.
            let shouldersStillVisible = legPress && [5,6].allSatisfy { i in
                guard let prior = previous?.joints[i] else { return false }
                let shoulder = joints[i]
                return min(shoulder.score, prior.score) >= 0.35 &&
                    hypot(shoulder.point.x-prior.point.x, shoulder.point.y-prior.point.y) <= 16
            } && max(joints[11].score,joints[12].score) >= 0.3 && min(joints[11].score,joints[12].score) >= 0.17
            guard hipsStillVisible || shouldersStillVisible else { return nil }
        }
        return CGPoint(x: core.map { $0.point.x }.reduce(0,+)/4, y: core.map { $0.point.y }.reduce(0,+)/4)
    }

    func angle(left: Bool, leg: Bool, inFrame: ((CGPoint) -> CGPoint)? = nil) -> LimbSample? {
        let first = (leg ? 11 : 5) + (left ? 0 : 1)
        let limb = [first, first+2, first+4].map { joints[$0] }
        guard let score = limb.map(\.score).min(), score >= (leg ? 0.25 : 0.35),
              let angle = JointGeometry.angle(from: limb[0].point, through: limb[1].point, to: limb[2].point) else { return nil }
        if leg {
            let thigh = hypot(limb[0].point.x-limb[1].point.x, limb[0].point.y-limb[1].point.y)
            let shin = hypot(limb[1].point.x-limb[2].point.x, limb[1].point.y-limb[2].point.y)
            guard min(thigh, shin) >= 12, min(thigh, shin) >= 0.45 * max(thigh, shin) else { return nil }
        }
        let points = inFrame.map { transform in limb.map { transform($0.point) } } ?? []
        // A rotated crop can contain black padding. Never count a leg inferred
        // outside the original movie. Unmapped crop-ranking calls remain valid.
        if leg, inFrame != nil, !points.allSatisfy(ClipPoseReader.insideFrame) { return nil }
        return LimbSample(angle: angle, score: score, points: points)
    }
}

/// Keep Vision's requests and observations inside this frame's worker. Only
/// the rectangles from the full image are needed to check the selected torso.
private func stationHumanBoxes(in image: CGImage) throws -> [CGRect] {
    try Task.checkCancellation()
    return try autoreleasepool {
        let request = VNDetectHumanRectanglesRequest()
        request.upperBodyOnly = false
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        try Task.checkCancellation()
        return (request.results ?? []).filter { $0.confidence >= 0.5 }.map(\.boundingBox)
    }
}

private final class StationPoseModel {
    let model: MLModel
    let rgb: MLMultiArray
    var reflected = false
    init() throws {
        guard let url = Bundle(for: StationPoseModel.self).url(forResource: "BenchLandmarks", withExtension: "mlmodelc") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let config = MLModelConfiguration()
        config.computeUnits = .all
        model = try MLModel(contentsOf: url, configuration: config)
        rgb = try MLMultiArray(shape: [1,3,256,192], dataType: .float32)
    }

    func measure(_ image: CGImage, crop: StationCrop) throws -> (pixels: [UInt8], pose: StationPose) {
        try autoreleasepool {
            let pixels = try crop.pixels(image)
            try Task.checkCancellation()
            return (pixels, try pose(pixels))
        }
    }

    func pose(_ rgba: [UInt8], alternate: Bool = false) throws -> StationPose {
        let reflected = self.reflected != alternate
        let size = 192 * 256
        let dest = rgb.dataPointer.assumingMemoryBound(to: Float.self)
        let means: [Float] = [123.675,116.28,103.53], deviations: [Float] = [58.395,57.12,57.375]
        for c in 0..<3 {
            for i in 0..<size {
                let source = reflected ? i + 191 - 2 * (i % 192) : i
                dest[c*size+i] = (Float(rgba[4*source+c])-means[c])/deviations[c]
            }
        }
        let input = try MLDictionaryFeatureProvider(dictionary: ["rgb": MLFeatureValue(multiArray: rgb)])
        let out = try model.prediction(from: input)
        func coordinates(_ name: String, _ bins: Int) throws -> [(Double,Double)] {
            guard let array = out.featureValue(for: name)?.multiArrayValue,
                  array.count == 17*bins, array.shape.count == 3 else { throw CocoaError(.coderInvalidValue) }
            let stride = array.strides[1].intValue, step = array.strides[2].intValue
            guard array.dataType == .float32 else { throw CocoaError(.coderInvalidValue) }
            let p = array.dataPointer.assumingMemoryBound(to: Float.self)
            return (0..<17).map { joint in
                let row = p.advanced(by: joint*stride)
                var best = 0
                for i in 1..<bins where row[i*step] > row[best*step] { best = i }
                return (Double(best)/2, Double(row[best*step]))
            }
        }
        let xs = try coordinates("simcc_x",384), ys = try coordinates("simcc_y",512)
        var joints = zip(xs,ys).map { x,y in StationJoint(point: CGPoint(x:x.0,y:y.0),score:min(x.1,y.1)) }
        if reflected {
            // Undo the horizontal transform in the 384 half-pixel bins,
            // then restore COCO left/right pairs before any identity check.
            joints = joints.map { StationJoint(point: CGPoint(x: 191.5 - $0.point.x, y: $0.point.y), score: $0.score) }
            for i in stride(from: 1, to: joints.count - 1, by: 2) { joints.swapAt(i, i + 1) }
        }
        return StationPose(joints: joints)
    }
}

/// Compare the user's shirt at several locations relative to the original torso.
/// The reference is fixed throughout a set, so gradual drift cannot replace it.
private struct BenchAppearance {
    let samples: [Double]
    init?(_ rgba: [UInt8], at center: CGPoint) {
        let x = Int(center.x.rounded()), y = Int(center.y.rounded())
        guard (18..<174).contains(x), (12..<244).contains(y) else { return nil }
        var values: [Double] = []
        for dy in stride(from: -9, through: 9, by: 3) {
            for dx in stride(from: -15, through: 15, by: 3) {
                let p = ((y+dy)*192+x+dx)*4
                for c in 0..<3 { values.append(Double(rgba[p+c])) }
            }
        }
        samples = values
    }
    func matches(_ other: Self) -> Bool {
        let errors = zip(samples,other.samples).map { abs($0.0-$0.1) }.sorted()
        return errors[errors.count/2] < 25 && errors[errors.count*4/5] < 55
    }
}

/// A seated pull changes the part of a shirt facing the camera. Compare the
/// color distribution inside its moving shoulder-to-hip quadrilateral.
private struct SeatedAppearance {
    let histogram: [Double]
    let shirtColors: [UInt8]
    let hips: CGPoint
    init?(_ rgba: [UInt8], pose: StationPose, legPress: Bool) {
        let p = pose.joints.map(\.point)
        hips = CGPoint(x: (p[11].x+p[12].x)/2, y: (p[11].y+p[12].y)/2)
        var counts = [Double](repeating: 0, count: 24)
        var channels = [[UInt8]](repeating: [], count: 3)
        for row in 0..<9 {
            // On a leg press the knees can cover the lower shirt as the sled comes down.
            let a = legPress ? CGFloat(0.10 + Double(row)*0.35/8) : CGFloat(0.18 + Double(row)*0.08)
            for col in 0..<9 {
                let b = CGFloat(0.18 + Double(col)*0.08)
                let left = CGPoint(x: p[5].x*(1-a)+p[11].x*a, y: p[5].y*(1-a)+p[11].y*a)
                let right = CGPoint(x: p[6].x*(1-a)+p[12].x*a, y: p[6].y*(1-a)+p[12].y*a)
                let x = Int((left.x*(1-b)+right.x*b).rounded()), y = Int((left.y*(1-b)+right.y*b).rounded())
                guard (0..<192).contains(x), (0..<256).contains(y) else { return nil }
                for c in 0..<3 {
                    let value = rgba[(y*192+x)*4+c]
                    if legPress { channels[c].append(value) }
                    else { counts[c*8 + Int(value)/32] += 1 }
                }
            }
        }
        histogram = counts.map { sqrt($0/243) }
        shirtColors = channels.flatMap { $0.sorted() }
    }

    func distance(to other: Self) -> Double {
        if !shirtColors.isEmpty {
            let difference = zip(shirtColors, other.shirtColors).reduce(0) { $0 + abs(Int($1.0)-Int($1.1)) }
            return Double(difference) / Double(shirtColors.count * 255)
        }
        return 1 - zip(histogram, other.histogram).reduce(0) { $0 + $1.0*$1.1 }
    }
}

extension ClipPoseReader {
    func analyzeFixedStation(seed: PoseFrame, index: Int, duration: Double,
                      trace: ((String) -> Void)?,
                      progress: @escaping @Sendable (Double) async -> Void) async throws -> MotionReview {
        let started = await processingTime()
        let selected = seed.people[index]
        let model = try StationPoseModel()
        let oriented = StationCrop(person: selected, image: seed.image, pulldown: usesPulldown, legPress: usesLegPress)
        var crop = oriented.unrotated
        var seedPixels = try crop.pixels(seed.image)
        model.reflected = usesLegPress && oriented.seatOnRight
        var seedPose = try model.pose(seedPixels)
        if usesBench && seedPose.benchHeadOnLeft {
            model.reflected = true
            seedPose = try model.pose(seedPixels)
        }
        if usesBench && seedPose.touchesCropEdge {
            // Enlarge only at selection, never when a different person enters.
            crop = crop.expandedForClippedJoints()
            seedPixels = try crop.pixels(seed.image)
            seedPose = try model.pose(seedPixels)
        }
        var movement = BilateralMovementTrack()
        var samples = 0, end = seed.time, stop: TrackingStop?
        var anchor: CGPoint?, appearance: BenchAppearance?
        var seatedSeed: SeatedAppearance?, seatedPrevious: SeatedAppearance?
        var previousPose: StationPose?
        var lastEvidence = seed.time
        trace?("station crop in source pixels=\(crop.rect), dimensions=\(seed.image.width)x\(seed.image.height), reflected=\(model.reflected)")
        var requested = seed.time
        var frames = frameBatch()
        defer { frames.cancel() }
        var input = seed.image, time = seed.time
        while requested < duration - 0.05 {
            try Task.checkCancellation()
            try await activity?.checkpoint()
            if requested > seed.time {
                guard let frame = try await frames.image(at: requested, before: duration - 0.05) else {
                    stop = .frameGap
                    break
                }
                try await activity?.checkpoint()
                input = frame.image
                time = frame.actualTime.seconds
                let continuity = FrameContinuity.check(previous: end, requested: requested, actual: time)
                if continuity == .gap { stop = .frameGap; break }
                guard time < duration else { break }
                if continuity == .repeated { requested += ClipFrameBatch.interval; continue }
            }
            let frameRequest = requested
            requested += ClipFrameBatch.interval
            let rgba: [UInt8]
            let fixedPose: StationPose
            let fullFrame: Result<[CGRect], Error>?
            if time == seed.time {
                (rgba, fixedPose) = (seedPixels, seedPose)
                fullFrame = nil
            } else if parallelStationChecks {
                // One immutable image per child. Join before advancing to the
                // next frame, and keep the model's mutable RGB buffer here.
                let image = input
                async let people = Result<[CGRect], Error> { try stationHumanBoxes(in: image) }
                (rgba, fixedPose) = try model.measure(image, crop: crop)
                fullFrame = await people
            } else {
                (rgba, fixedPose) = try model.measure(input, crop: crop)
                fullFrame = nil
            }
            try Task.checkCancellation()
            let issue: TrackingStop? = try autoreleasepool {
                var pose = fixedPose
                var limbPose = pose
                var identityOnly = false
                var leftVerified = false, rightVerified = false
                var center = pose.torso(lockedTo: samples == 0 ? nil : seedPose, previous: previousPose, legPress: usesLegPress)
                if usesLegPress && time != seed.time && (pose.strongestLeg < 0.45 || center == nil) {
                    func measured(in view: StationCrop, flip: Bool = false) throws -> StationPose {
                        try Task.checkCancellation()
                        let alternate = try model.pose(view.pixels(input), alternate: flip)
                        return StationPose(joints: alternate.joints.map {
                            StationJoint(point: view.originalPoint($0.point), score: $0.score)
                        })
                    }
                    let mapped = try measured(in: oriented)
                    if mapped.sameTorso(as: pose),
                       let alternateCenter = mapped.torso(lockedTo: seedPose, previous: previousPose, legPress: true) {
                        if mapped.strongestLeg > pose.strongestLeg { limbPose = mapped }
                        // Keep the identity anchor in the same view when only the leg is obscured.
                        if center == nil {
                            pose = mapped
                            center = alternateCenter
                        }
                    }
                    // At the bottom the thighs may hide the hips at one tilt.
                    // Only retry this same crop while both shoulders still
                    // match the last accepted frame. Never reuse an old knee.
                    if center == nil, let previousPose, fixedPose.shouldersMatch(previousPose) {
                        var torsoOnly: (StationPose, CGPoint)?
                        let views = oriented.intermediateTilts.map { ($0, false) } + [(crop, true), (oriented, true)]
                        for (intermediate, flip) in views {
                            let candidate = try measured(in: intermediate, flip: flip)
                            if let recovered = candidate.recoveredLegPressCenter(
                                fixed: fixedPose, previous: previousPose, seed: seedPose
                            ) {
                                pose = candidate
                                limbPose = candidate
                                center = recovered
                                break
                            } else if let at = candidate.identityOnlyCenter(
                                fixed: fixedPose, previous: previousPose, seed: seedPose, gap: time - lastEvidence
                            ) {
                                torsoOnly = (candidate, at)
                                leftVerified = leftVerified || candidate.corroboratesLeg(of: fixedPose, left: true)
                                rightVerified = rightVerified || candidate.corroboratesLeg(of: fixedPose, left: false)
                            } else if let trace {
                                let core = [5,6,11,12].map { String(describing: candidate.joints[$0]) }
                                trace("station alternate rejected t=\(time) leg=\(candidate.strongestLeg) core=\(core) prior=\(candidate.shouldersMatch(previousPose))")
                            }
                        }
                        if center == nil, let torsoOnly {
                            (pose, center) = torsoOnly
                            identityOnly = true
                        }
                    }
                }
                guard let torso = center else {
                    if let trace {
                        let core = [5,6,11,12].map { String(describing: pose.joints[$0]) }
                        trace("station insufficient torso t=\(time), joints=\(core), gap=\(time-lastEvidence), previous=\([5,6,11,12].compactMap { previousPose?.joints[$0] }), seed=\([5,6,11,12].map { seedPose.joints[$0] })")
                    }
                    return .personMissing
                }
                func inFrame(_ point: CGPoint) -> CGPoint {
                    let location = crop.normalized(point, image: input)
                    return CGPoint(x: location.x, y: 1 - location.y)
                }
                let left = identityOnly && !leftVerified ? nil : limbPose.angle(left: true, leg: usesLegPress, inFrame: inFrame)
                let right = identityOnly && !rightVerified ? nil : limbPose.angle(left: false, leg: usesLegPress, inFrame: inFrame)
                if let trace {
                    trace("station frame t=\(time) torso=\(torso), left=\(String(describing: left)), right=\(String(describing: right))")
                }
                if usesPulldown || usesLegPress {
                    guard let current = SeatedAppearance(rgba, pose: pose, legPress: usesLegPress) else { return .personMissing }
                    if let anchor, let seatedSeed, let seatedPrevious {
                        let step = hypot(current.hips.x-seatedPrevious.hips.x, current.hips.y-seatedPrevious.hips.y)
                        guard hypot(torso.x-anchor.x, torso.y-anchor.y) <= (usesLegPress ? 32 : 24),
                              hypot(current.hips.x-seatedSeed.hips.x, current.hips.y-seatedSeed.hips.y) <= 32,
                              !usesLegPress || step <= 14,
                              current.distance(to: seatedPrevious) < (usesLegPress ? 0.24 : 0.18),
                              current.distance(to: seatedSeed) < (usesLegPress ? 0.24 : 0.60)
                        else {
                            trace?("station seated identity at \(time): torso=\(torso), anchor=\(anchor), pelvis=\(current.hips), seed pelvis=\(seatedSeed.hips), appearance change=\(current.distance(to: seatedPrevious)), from seed=\(current.distance(to: seatedSeed))")
                            return .weakTrack
                        }
                    } else {
                        guard pose.matchesSelectedLimb(selected, crop: crop, image: input, leg: usesLegPress),
                              !seed.people.indices.contains(where: { $0 != index && pose.matchesSelectedLimb(seed.people[$0], crop: crop, image: input, leg: usesLegPress) })
                        else { return .uncertainMatch }
                        seatedSeed = current
                        anchor = torso
                    }
                    seatedPrevious = current
                } else {
                    guard let current = BenchAppearance(rgba, at: torso) else { return .personMissing }
                    if let anchor, let appearance {
                        guard hypot(torso.x-anchor.x,torso.y-anchor.y) <= 22, appearance.matches(current) else { return .weakTrack }
                    } else {
                        let at = crop.normalized(torso,image: input)
                        guard selected.box.insetBy(dx:-0.025,dy:-0.025).contains(at),
                              !seed.people.indices.contains(where:{ $0 != index && seed.people[$0].box.contains(at) }) else { return .uncertainMatch }
                        anchor = torso
                        appearance = current
                    }
                }
                // Reject people overlapping the selected torso, including a spotter
                // entering from outside the fixed crop.
                // Surface Vision errors at the same point as the serial path.
                // A failed crop identity check must still stop tracking first.
                let boxes = try fullFrame?.get() ?? stationHumanBoxes(in: input)
                let owner = crop.normalized(torso,image:input)
                let overOwner = boxes.filter { $0.contains(owner) }
                if overOwner.count > 1 { return .uncertainMatch }
                if usesBench, let box = overOwner.first, box.maxY > owner.y + crop.rect.height/CGFloat(input.height)*0.45,
                   box.height > crop.rect.height/CGFloat(input.height)*0.8 { return .uncertainMatch }
                // The seat, shirt and initial torso stay anchored to the
                // original selection. Advance the short-term comparison to
                // the actual frame of the last corroborated measurement.
                // A torso-only frame must not renew either reference.
                if !identityOnly || left != nil || right != nil {
                    previousPose = identityOnly ? fixedPose : pose
                    lastEvidence = time
                }
                movement.add(left: left, right: right, at: time, requestedTime: frameRequest)
                samples += 1
                end = time
                return nil
            }
            if let issue {
                trace?("time=\(time) station stopped: \(issue.rawValue), confirmed samples=\(samples)")
                stop = issue
                break
            }
            if samples.isMultiple(of:4) { await progress((end-seed.time)/max(0.125,duration-seed.time)) }
        }
        let finished = await processingTime()
        return movement.review(start: seed.time, end: end, samples: samples, stop: stop,
                               processingSeconds: max(0, finished - started), usesKnee: usesLegPress)
    }
}
