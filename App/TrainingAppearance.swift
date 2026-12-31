import CoreGraphics
import Foundation
import Vision

/// A short-lived, six-byte outfit cue. Neither the photo, the coordinates nor
/// any facial features are kept. Never treat an outfit as proof of identity.
struct TrainingAppearance: Equatable, Sendable {
    private let shirt: Color
    private let shorts: Color

    init?(frame: PoseFrame, person: Int) {
        guard frame.people.indices.contains(person), let looks = Self.measure(frame),
              looks[person].uniqueIndex(in: looks) == person else { return nil }
        self = looks[person]
    }

    func match(in frame: PoseFrame) -> Int? {
        guard let looks = Self.measure(frame) else { return nil }
        return uniqueIndex(in: looks)
    }

    enum OpeningEvidence: Equatable { case match, unclear, conflict }

    // Distinguish an unreadable colour patch from a measured mismatch.
    // A partial observation cannot vote for the wearer. A different
    // visible garment can still veto them. Never discard a second person.
    func openingEvidence(in frame: PoseFrame) -> OpeningEvidence {
        guard frame.people.count == 1, let person = frame.people.first,
              let pixels = Pixels(frame.image), let torso = Torso(person) else { return .conflict }
        let upper = torso.shirt(in: pixels)
        let lower = Self.lowerColor(pixels, person: person)
        if let upper, let lower, let candidate = Self(top: upper, bottom: lower) {
            return distance(to: candidate) <= 1 ? .match : .conflict
        }
        if let upper, abs(upper.light - shirt.light) > 32 || shirt.chromaChange(upper) > 18 { return .conflict }
        if let lower, abs(lower.light - shorts.light) > 32 || shorts.chromaChange(lower) > 20 { return .conflict }
        return upper != nil || lower != nil ? .unclear : .conflict
    }

    private func uniqueIndex(in looks: [Self]) -> Int? {
        var match: Int?
        for (index, candidate) in looks.enumerated() {
            let difference = distance(to: candidate)
            // A near miss is still a plausible second wearer. Never let sort
            // order, proximity to the camera, or having a single person decide.
            guard difference <= 1.45 else { continue }
            guard difference <= 1, match == nil else { return nil }
            match = index
        }
        return match
    }

    private func distance(to other: Self) -> Double {
        let upper = shirt.light - other.shirt.light
        let lower = shorts.light - other.shorts.light
        // Mild illumination changes can move both regions together. A colour
        // or contrast change in just one garment is stronger contrary evidence.
        let topTint = shirt.chromaChange(other.shirt)
        let lowerTint = shorts.chromaChange(other.shorts)
        return max(abs(upper + lower) / 64, abs(upper - lower) / 36,
                   topTint / 18, lowerTint / 20, (topTint + lowerTint) / 27)
    }

    private static func measure(_ frame: PoseFrame) -> [Self]? {
        guard !frame.people.isEmpty else { return nil }
        for (i, person) in frame.people.enumerated() {
            let box = person.box
            guard !box.isEmpty, !box.isInfinite else { return nil }
            let margin = max(0.01, min(box.width, box.height) * 0.15)
            let padded = box.insetBy(dx: -margin, dy: -margin)
            guard !frame.people.indices.contains(where: { $0 != i && padded.intersects(frame.people[$0].box) })
            else { return nil }
        }
        guard let pixels = Pixels(frame.image) else { return nil }
        // Never silently remove an obscured person and promote the remaining
        // candidate. Ask for a clearer frame or a manual choice instead.
        var results: [Self] = []
        for person in frame.people {
            guard let look = Self(pixels: pixels, person: person) else { return nil }
            results.append(look)
        }
        return results
    }

    private typealias Joint = VNHumanBodyPoseObservation.JointName

    private static func point(_ name: Joint, on person: PosePerson) -> CGPoint? {
        guard let joint = person.joints[name], joint.confidence >= 0.4,
              (0...1).contains(joint.location.x), (0...1).contains(joint.location.y) else { return nil }
        return CGPoint(x: joint.location.x, y: 1 - joint.location.y)
    }

    private struct Torso {
        let neck: CGPoint
        let waist: CGPoint

        init?(_ person: PosePerson) {
            let sides: [(Joint, Joint)] = [(.leftShoulder, .leftHip), (.rightShoulder, .rightHip)]
            var upper: [CGPoint] = [], lower: [CGPoint] = []
            for (shoulder, hip) in sides {
                guard let s = TrainingAppearance.point(shoulder, on: person),
                      let h = TrainingAppearance.point(hip, on: person) else { continue }
                upper.append(s)
                lower.append(h)
            }
            func middle(_ points: [CGPoint]) -> CGPoint? {
                guard let a = points.first, let b = points.last else { return nil }
                return CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            }
            guard let a = middle(upper), let b = middle(lower) else { return nil }
            neck = a
            waist = b
        }

        func shirt(in pixels: Pixels) -> Color? {
            Color.median(pixels.strip(pixels.location(neck), pixels.location(waist),
                                      start: 0.20, end: 0.66, minimum: 18))
        }

        func direction(in image: CGImage) -> CGPoint? {
            let dx = (waist.x - neck.x) * CGFloat(image.width)
            let dy = (waist.y - neck.y) * CGFloat(image.height)
            guard hypot(dx, dy) >= 18 else { return nil }
            return CGPoint(x: dx, y: dy)
        }
    }

    // Compare adjacent observations within a clip, never the angle of a
    // standing training photo against a prone or seated exercise.
    static func didReverse(_ first: PosePerson, in image: CGImage, _ second: PosePerson, in next: CGImage) -> Bool {
        guard let a = Torso(first)?.direction(in: image), let b = Torso(second)?.direction(in: next)
        else { return false }
        return a.x * b.x + a.y * b.y < 0
    }

    /// Negative evidence only, after optical tracking and the two-way torso
    /// match have succeeded. Created afresh for each user-selected segment.
    struct ClipContinuity {
        private enum View { case both, left, right }
        private struct Shorts {
            let view: View
            let color: Color
        }
        private let originalShirt: Color?
        private let originalShorts: Shorts?
        private var missing: [TorsoLocation] = []

        init(person: PosePerson, image: CGImage) {
            let pixels = Pixels(image)
            let shirt = pixels.flatMap { Torso(person)?.shirt(in: $0) }
            originalShirt = shirt
            originalShorts = pixels.flatMap { Self.clearShorts(in: $0, person: person, shirt: shirt) }
        }

        private struct Thigh {
            let hip, knee, center: CGPoint
            let length: CGFloat
            let confidence: Float

            init?(_ person: PosePerson, _ pixels: Pixels, _ hipName: Joint, _ kneeName: Joint) {
                guard let h = person.joints[hipName], let k = person.joints[kneeName],
                      h.confidence > 0, k.confidence > 0,
                      (0...1).contains(h.location.x), (0...1).contains(h.location.y),
                      (0...1).contains(k.location.x), (0...1).contains(k.location.y) else { return nil }
                confidence = min(h.confidence, k.confidence)
                hip = pixels.location(CGPoint(x: h.location.x, y: 1 - h.location.y))
                knee = pixels.location(CGPoint(x: k.location.x, y: 1 - k.location.y))
                let dx = knee.x - hip.x, dy = knee.y - hip.y
                length = hypot(dx, dy)
                guard length > 0 else { return nil }
                center = CGPoint(x: hip.x + 0.375 * dx, y: hip.y + 0.375 * dy)
            }
        }

        // Check the two patches against one shared colour. An occluded area
        // cannot be rescued by a good reading elsewhere on the garment.
        private static func uniform(_ a: [Color], _ b: [Color], minimum: Int) -> Color? {
            guard a.count == 35, b.count == 35, let color = Color.median(a + b) else { return nil }
            for patch in [a, b] {
                let stable = patch.filter { $0.chromaChange(color) <= 16 && abs($0.light - color.light) <= 32 }
                guard stable.count >= minimum else { return nil }
            }
            return color
        }

        private static func clearShorts(in pixels: Pixels, person: PosePerson, shirt: Color?) -> Shorts? {
            guard let shirt, let left = Thigh(person, pixels, .leftHip, .leftKnee),
                  let right = Thigh(person, pixels, .rightHip, .rightKnee) else { return nil }
            let apart = hypot(left.center.x - right.center.x, left.center.y - right.center.y) >
                0.145 * (left.length + right.length)
            if apart && min(left.confidence, right.confidence) >= 0.65 {
                let a = pixels.strip(left.hip, left.knee, start: 0.25, end: 0.50, minimum: 18)
                let b = pixels.strip(right.hip, right.knee, start: 0.25, end: 0.50, minimum: 18)
                guard let color = uniform(a, b, minimum: 28),
                      TrainingAppearance(top: shirt, bottom: color) != nil,
                      shirt.chromaChange(color) > 26 || abs(shirt.light - color.light) > 50 else { return nil }
                return Shorts(view: .both, color: color)
            }
            // In profile, require a clear near side and two disjoint strips
            // on it. A missing far joint or two tied projections is ambiguous.
            let useLeft = left.confidence > right.confidence
            let near = useLeft ? left : right
            guard near.confidence >= 0.85, abs(left.confidence - right.confidence) >= 0.15,
                  near.length >= 40 else { return nil }
            let a = pixels.strip(near.hip, near.knee, start: 0.21, end: 0.33, minimum: 40)
            let b = pixels.strip(near.hip, near.knee, start: 0.38, end: 0.50, minimum: 40)
            guard let color = uniform(a, b, minimum: 32) else { return nil }
            return Shorts(view: useLeft ? .left : .right, color: color)
        }

        mutating func conflicts(from previous: PoseFrame, selected: Int, to current: PoseFrame, candidate: Int) -> Bool {
            guard previous.people.indices.contains(selected), current.people.indices.contains(candidate)
            else { return true }
            let person = current.people[candidate]
            guard previous.image.width == current.image.width, previous.image.height == current.image.height,
                  !previous.people[selected].torso.changesLane(to: person.torso, width: current.image.width,
                                                               height: current.image.height) else { return true }
            if missing.contains(where: { $0.uniqueMatch(in: [person.torso]) != nil }) { return true }
            if TrainingAppearance.didReverse(previous.people[selected], in: previous.image, person, in: current.image) {
                return true
            }
            // A partially hidden knee or low contrast can invalidate an
            // enrollment photo without contradicting an ongoing movement.
            // Never learn a new garment from a later, possibly occluded frame.
            if let originalShirt, let torso = Torso(person), let pixels = Pixels(current.image),
               let shirt = torso.shirt(in: pixels) {
                if originalShirt.chromaChange(shirt) > 38 || abs(originalShirt.light - shirt.light) > 72 {
                    return true
                }
                if let originalShorts, let shorts = Self.clearShorts(in: pixels, person: person, shirt: shirt),
                   originalShorts.view == shorts.view, originalShorts.color.differentHue(from: shorts.color) {
                    // Low-contrast clothing at the start is common in profile.
                    // Neither shirt (e.g. a loose hem) can prove a substitution.
                    if shorts.view == .both || (shorts.color.differentHue(from: originalShirt) &&
                        shorts.color.differentHue(from: shirt)) { return true }
                }
            }
            // One missed detection must not erase a nearby bystander. A
            // farther lifter in a separate lane expires after one more check.
            let candidates = current.people.map(\.torso)
            missing = previous.people.indices.compactMap { i in
                guard i != selected else { return nil }
                let other = previous.people[i].torso
                return other.uniqueMatch(in: candidates) == nil ? other : nil
            }
            return false
        }
    }

    private init?(pixels: Pixels, person: PosePerson) {
        guard let top = Torso(person)?.shirt(in: pixels),
              let bottom = Self.lowerColor(pixels, person: person) else { return nil }
        self.init(top: top, bottom: bottom)
    }

    private static func lowerColor(_ pixels: Pixels, person: PosePerson) -> Color? {
        let sides: [(Joint, Joint)] = [(.leftHip, .leftKnee), (.rightHip, .rightKnee)]
        var lower: [Color] = []
        for (hip, knee) in sides {
            if let h = Self.point(hip, on: person), let k = Self.point(knee, on: person) {
                // A loose shirt may cover the waistband, especially when Vision
                // puts the hip above the seam. Stay on the upper half of the
                // thigh and keep the same coverage, contrast and ambiguity checks.
                lower += pixels.strip(pixels.location(h), pixels.location(k), start: 0.25, end: 0.50, minimum: 12)
            }
        }
        return Color.median(lower)
    }

    private init?(top: Color, bottom: Color) {
        guard max(top.light, bottom.light) >= 45, min(top.light, bottom.light) <= 225,
              abs(top.light - bottom.light) >= 36 || top.chromaChange(bottom) >= 20 ||
                (max(top.saturation, bottom.saturation) >= 22 && abs(top.light - bottom.light) >= 15)
        else { return nil }
        shirt = top
        shorts = bottom
    }

    private struct Color: Equatable, Sendable {
        let r, g, b: UInt8
        var saturation: UInt8 { max(r, g, b) - min(r, g, b) }
        var light: Double { (Double(r) + 2 * Double(g) + Double(b)) / 4 }

        func chromaChange(_ other: Self) -> Double {
            let shift = light - other.light
            return max(abs(Double(r) - Double(other.r) - shift),
                       abs(Double(g) - Double(other.g) - shift),
                       abs(Double(b) - Double(other.b) - shift))
        }

        // A shadow can attenuate all three channels. Compare the direction
        // of the tint as well, without magnifying noise in neutral fabrics.
        func differentHue(from other: Self) -> Bool {
            guard (18...230).contains(light), (18...230).contains(other.light),
                  chromaChange(other) > 38 else { return false }
            let scale = max(36, Double(saturation)), otherScale = max(36, Double(other.saturation))
            func difference(_ x: UInt8, _ y: UInt8) -> Double {
                abs((Double(x) - light) / scale - (Double(y) - other.light) / otherScale)
            }
            let dr = difference(r, other.r), dg = difference(g, other.g), db = difference(b, other.b)
            return dr * dr + dg * dg + db * db > 0.60 * 0.60
        }

        static func median(_ values: [Self]) -> Self? {
            guard values.count >= 28 else { return nil }
            let mid = values.count / 2
            let color = Self(r: values.map(\.r).sorted()[mid], g: values.map(\.g).sorted()[mid],
                             b: values.map(\.b).sorted()[mid])
            let consistent = values.filter { abs($0.light - color.light) <= 52 && $0.chromaChange(color) <= 28 }
            return consistent.count * 5 >= values.count * 3 ? color : nil
        }
    }

    private struct Pixels {
        let width, height: Int
        let rgba: [UInt8]

        init?(_ image: CGImage) {
            let scale = min(1, 720 / Double(max(image.width, image.height)))
            let w = Int(Double(image.width) * scale), h = Int(Double(image.height) * scale)
            guard w > 0, h > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
            var buffer = [UInt8](repeating: 0, count: w * h * 4)
            let drawn = buffer.withUnsafeMutableBytes { storage -> Bool in
                guard let context = CGContext(data: storage.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                              bytesPerRow: w * 4, space: space,
                                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue |
                                                CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
                context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
                return true
            }
            guard drawn else { return nil }
            width = w
            height = h
            rgba = buffer
        }

        func location(_ point: CGPoint) -> CGPoint {
            CGPoint(x: point.x * CGFloat(width), y: point.y * CGFloat(height))
        }

        // Follow the shoulder–hip and hip–knee axes, including a side-on or
        // horizontal pose, without sampling the head or storing body shape.
        func strip(_ a: CGPoint, _ b: CGPoint, start: CGFloat, end: CGFloat, minimum: CGFloat) -> [Color] {
            let dx = b.x - a.x, dy = b.y - a.y
            guard hypot(dx, dy) >= minimum else { return [] }
            var samples: [Color] = []
            for row in 0..<7 {
                let t = start + (end - start) * CGFloat(row) / 6
                for column in -2...2 {
                    let across = CGFloat(column) * 0.035
                    let x = Int((a.x + dx * t - dy * across).rounded())
                    let y = Int((a.y + dy * t + dx * across).rounded())
                    guard (0..<width).contains(x), (0..<height).contains(y) else { continue }
                    let i = (y * width + x) * 4
                    samples.append(Color(r: rgba[i], g: rgba[i + 1], b: rgba[i + 2]))
                }
            }
            return samples
        }
    }
}
