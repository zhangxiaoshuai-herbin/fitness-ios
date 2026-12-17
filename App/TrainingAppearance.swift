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

    private init?(pixels: Pixels, person: PosePerson) {
        typealias Joint = VNHumanBodyPoseObservation.JointName
        func point(_ name: Joint) -> CGPoint? {
            guard let joint = person.joints[name], joint.confidence >= 0.4,
                  (0...1).contains(joint.location.x), (0...1).contains(joint.location.y) else { return nil }
            return CGPoint(x: joint.location.x * CGFloat(pixels.width), y: (1 - joint.location.y) * CGFloat(pixels.height))
        }
        let sides: [(Joint, Joint, Joint)] = [(.leftShoulder, .leftHip, .leftKnee),
                                             (.rightShoulder, .rightHip, .rightKnee)]
        var shoulders: [CGPoint] = [], hips: [CGPoint] = []
        var lower: [Color] = []
        for (shoulder, hip, knee) in sides {
            guard let h = point(hip) else { continue }
            if let s = point(shoulder) {
                shoulders.append(s)
                hips.append(h)
            }
            if let k = point(knee) {
                lower += pixels.strip(h, k, start: 0.14, end: 0.41, minimum: 12)
            }
        }
        func middle(_ points: [CGPoint]) -> CGPoint? {
            guard let a = points.first, let b = points.last else { return nil }
            return CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        }
        guard let neck = middle(shoulders), let waist = middle(hips),
              let top = Color.median(pixels.strip(neck, waist, start: 0.20, end: 0.66, minimum: 18)),
              let bottom = Color.median(lower),
              max(top.light, bottom.light) >= 45, min(top.light, bottom.light) <= 225,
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
