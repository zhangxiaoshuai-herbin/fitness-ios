import AVFoundation
import CoreML
import Vision

/// The crop stays fixed to the lifter selected on a stationary bench. The pose
/// network never chooses a new person or follows the most active region.
struct BenchCrop {
    let rect: CGRect // source pixels, top-left origin

    init(person: PosePerson, image: CGImage) {
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let extent = max(person.box.width * w, person.box.height * h)
        let height = min(h * 1.5, max(h * 0.30, extent * 5.6))
        let size = CGSize(width: height * 0.75, height: height)
        let center = CGPoint(x: person.torso.center.x * w, y: (1 - person.torso.center.y) * h)
        rect = CGRect(x: center.x - size.width/2, y: center.y - size.height/2, width: size.width, height: size.height)
    }

    private init(rect: CGRect) { self.rect = rect }

    func expandedForClippedJoints() -> Self {
        BenchCrop(rect: rect.insetBy(dx: -0.225 * rect.width, dy: -0.225 * rect.height))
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
            ctx.draw(image, in: CGRect(x: -rect.minX * scale, y: 256 + (rect.minY - CGFloat(image.height)) * scale,
                                       width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale))
        }
        return rgba
    }

    func normalized(_ point: CGPoint, image: CGImage) -> CGPoint {
        CGPoint(x: (rect.minX + point.x * rect.width/192) / CGFloat(image.width),
                y: 1 - (rect.minY + point.y * rect.height/256) / CGFloat(image.height))
    }
}

private struct BenchJoint {
    let point: CGPoint
    let score: Double
}

private struct BenchPose {
    let joints: [BenchJoint]

    var touchesCropEdge: Bool {
        joints.contains { joint in
            joint.score >= 0.35 && (joint.point.x < 8 || joint.point.x > 184 || joint.point.y < 10 || joint.point.y > 246)
        }
    }

    func torso(lockedTo seed: BenchPose?) -> CGPoint? {
        let core = [5, 6, 11, 12].map { joints[$0] }
        let clear = core.filter { $0.score >= 0.35 }.count >= 3 && core.allSatisfy { $0.score >= 0.17 }
        if !clear {
            // A lowered bar can obscure one shoulder. Both hips must still be
            // confidently on the originally selected bench at the same position.
            guard let seed, max(joints[5].score, joints[6].score) >= 0.27,
                  [11, 12].allSatisfy({ i in
                      let hip = joints[i], original = seed.joints[i]
                      return hip.score >= 0.4 && original.score >= 0.4 &&
                          hypot(hip.point.x - original.point.x, hip.point.y - original.point.y) < 16
                  }) else { return nil }
        }
        return CGPoint(x: core.map { $0.point.x }.reduce(0,+)/4, y: core.map { $0.point.y }.reduce(0,+)/4)
    }

    func arm(_ left: Bool) -> (angle: Double, score: Double)? {
        let arm = (left ? [5, 7, 9] : [6, 8, 10]).map { joints[$0] }
        guard let score = arm.map(\.score).min(), score >= 0.35,
              let angle = JointGeometry.angle(from: arm[0].point, through: arm[1].point, to: arm[2].point) else { return nil }
        return (angle, score)
    }
}

private final class BenchPoseModel {
    let model: MLModel
    let rgb: MLMultiArray
    init() throws {
        guard let url = Bundle(for: BenchPoseModel.self).url(forResource: "BenchLandmarks", withExtension: "mlmodelc") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let config = MLModelConfiguration()
        config.computeUnits = .all
        model = try MLModel(contentsOf: url, configuration: config)
        rgb = try MLMultiArray(shape: [1,3,256,192], dataType: .float32)
    }

    func pose(_ rgba: [UInt8]) throws -> BenchPose {
        let size = 192 * 256
        let dest = rgb.dataPointer.assumingMemoryBound(to: Float.self)
        let means: [Float] = [123.675,116.28,103.53], deviations: [Float] = [58.395,57.12,57.375]
        for c in 0..<3 {
            for i in 0..<size { dest[c*size+i] = (Float(rgba[4*i+c])-means[c])/deviations[c] }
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
        return BenchPose(joints: zip(xs,ys).map { x,y in BenchJoint(point: CGPoint(x:x.0,y:y.0),score:min(x.1,y.1)) })
    }
}

/// Each elbow has its own cycle state. Visibility across the observed interval
/// decides which track supplies the report, independently of its rep count.
struct BenchArmTrack {
    private var counter = MovementCycle()
    private(set) var cycles: [ObservedCycle] = []
    private(set) var visible = 0
    private var confidenceSum = 0.0
    private var previousTime: Double?
    private var lastVisible: Double?
    private var lastAngle: Double?
    private var jointMissing = false
    private(set) var longestGap = 0.0
    private var returnOnset: Double?
    private var returnPeak = 0.0

    mutating func add(_ value: (angle: Double, score: Double)?, at time: Double) {
        if let value {
            if jointMissing {
                // Retain an already observed phase across a single sample only
                // when the same arm is still visibly in that same end position.
                let samePhase = lastAngle.map { ($0 <= 105 && value.angle <= 105) || ($0 >= 150 && value.angle >= 150) } ?? false
                if !samePhase || time - (lastVisible ?? time) > 0.26 {
                    _ = counter.add(angle: nil, at: time)
                }
                jointMissing = false
            }
            visible += 1
            confidenceSum += value.score
            lastVisible = time
            lastAngle = value.angle
        } else {
            let start = lastVisible ?? previousTime ?? time
            lastVisible = start
            longestGap = max(longestGap, time - start)
            jointMissing = true
            returnOnset = nil
            previousTime = time
            return
        }
        previousTime = time
        // The first extension threshold marks entry into the return, not always
        // the top of the press. Refine the playback timestamp on this same arm.
        if let onset = returnOnset {
            if let value, time - onset <= 0.375, value.angle >= returnPeak - 3 {
                if value.angle > returnPeak + 2, let previous = cycles.last {
                    cycles[cycles.count-1] = ObservedCycle(start: previous.start, bent: previous.bent, end: time)
                    returnPeak = value.angle
                }
            } else { returnOnset = nil }
        }
        if counter.add(angle: value?.angle, at: time), let cycle = counter.lastCompletion {
            cycles.append(cycle)
            returnOnset = time
            returnPeak = value?.angle ?? 180
        }
    }

    func preferred(over other: Self) -> Bool {
        if visible != other.visible { return visible > other.visible }
        return confidenceSum >= other.confidenceSum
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

extension ClipPoseReader {
    func analyzeBench(seed: PoseFrame, index: Int, duration: Double,
                      trace: ((String) -> Void)?,
                      progress: @escaping @Sendable (Double) async -> Void) async throws -> MotionReview {
        let started = ProcessInfo.processInfo.systemUptime
        let selected = seed.people[index]
        let model = try BenchPoseModel()
        var crop = BenchCrop(person: selected, image: seed.image)
        var seedPixels = try crop.pixels(seed.image)
        var seedPose = try model.pose(seedPixels)
        if seedPose.touchesCropEdge {
            // Enlarge only at selection, never when a different person enters.
            crop = crop.expandedForClippedJoints()
            seedPixels = try crop.pixels(seed.image)
            seedPose = try model.pose(seedPixels)
        }
        var leftArm = BenchArmTrack(), rightArm = BenchArmTrack()
        var samples = 0, end = seed.time, stop: TrackingStop?
        var anchor: CGPoint?, appearance: BenchAppearance?
        trace?("bench crop in source pixels=\(crop.rect), dimensions=\(seed.image.width)x\(seed.image.height)")
        var requested = seed.time
        var lastTime = -Double.infinity
        var input = seed.image, time = seed.time
        while requested < duration - 0.05 {
            try Task.checkCancellation()
            if requested > seed.time {
                let frame = try await generator.image(at: CMTime(seconds: requested, preferredTimescale: 600))
                input = frame.image
                time = frame.actualTime.seconds
            }
            requested += 0.125
            guard time > lastTime else { continue }
            lastTime = time
            let issue: TrackingStop? = try autoreleasepool {
                let rgba = time == seed.time ? seedPixels : try crop.pixels(input)
                let pose = time == seed.time ? seedPose : try model.pose(rgba)
                guard let torso = pose.torso(lockedTo: samples == 0 ? nil : seedPose),
                      let current = BenchAppearance(rgba,at:torso) else {
                    if let trace {
                        let core = [5,6,11,12].map { String(describing: pose.joints[$0]) }
                        trace("bench insufficient torso t=\(time), joints=\(core)")
                    }
                    return .personMissing
                }
                if let trace {
                    trace("bench frame t=\(time) torso=\(torso), left=\(String(describing: pose.arm(true))), right=\(String(describing: pose.arm(false)))")
                }
                if let anchor, let appearance {
                    guard hypot(torso.x-anchor.x,torso.y-anchor.y) <= 22, appearance.matches(current) else { return .weakTrack }
                } else {
                    let at = crop.normalized(torso,image: input)
                    guard selected.box.insetBy(dx:-0.025,dy:-0.025).contains(at),
                          !seed.people.indices.contains(where:{ $0 != index && seed.people[$0].box.contains(at) }) else { return .uncertainMatch }
                    anchor = torso
                    appearance = current
                }
                // Reject people overlapping the selected torso, including a spotter
                // entering from outside the fixed crop.
                let request = VNDetectHumanRectanglesRequest()
                request.upperBodyOnly = false
                try VNImageRequestHandler(cgImage:input,options:[:]).perform([request])
                let owner = crop.normalized(torso,image:input)
                let boxes = (request.results ?? []).filter { $0.confidence >= 0.5 }.map(\.boundingBox)
                let overOwner = boxes.filter { $0.contains(owner) }
                if overOwner.count > 1 { return .uncertainMatch }
                if let box = overOwner.first, box.maxY > owner.y + crop.rect.height/CGFloat(input.height)*0.45,
                   box.height > crop.rect.height/CGFloat(input.height)*0.8 { return .uncertainMatch }
                leftArm.add(pose.arm(true), at: time)
                rightArm.add(pose.arm(false), at: time)
                samples += 1
                end = time
                return nil
            }
            if let issue {
                trace?("time=\(time) bench stopped: \(issue.rawValue), confirmed samples=\(samples)")
                stop = issue
                break
            }
            if samples.isMultiple(of:4) { await progress((end-seed.time)/max(0.125,duration-seed.time)) }
        }
        let arm = leftArm.preferred(over: rightArm) ? leftArm : rightArm
        let conflicting = samples >= 8 && min(leftArm.visible,rightArm.visible) >= Int(ceil(Double(samples) * 0.9))
            && leftArm.cycles.count != rightArm.cycles.count
        let cycles = conflicting ? [] : arm.cycles
        if conflicting && stop == nil { stop = .inconsistentArms }
        return MotionReview(start:seed.time,end:end,completions:cycles.map(\.end),visibleSamples:arm.visible,samples:samples,
                            interrupted:stop != nil,processingSeconds:ProcessInfo.processInfo.systemUptime-started,
                            cycles:cycles,stopReason:stop,longestJointGap:arm.longestGap)
    }
}
