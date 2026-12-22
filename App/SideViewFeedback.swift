import Foundation
import Vision

/// Retain only one replay point. Profiles are transient and belong to a
/// single continuous analysis of the selected person.
struct SideViewCue: Codable, Equatable {
    enum Issue: String, Codable { case hipsFirst, hipsHigh, hipsLow }
    let issue: Issue
    let index: Int
    let time: Double
}

struct SideViewTrack {
    private struct Profile {
        let shoulder: Double
        let hip: Double
        let ankle: Double
        let length: Double
        let offset: Double?
    }

    private struct Sample {
        let time: Double
        let profile: Profile?
    }

    private var samples: [Sample] = []
    let pushup: Bool

    init(pushup: Bool) { self.pushup = pushup }

    mutating func add(_ person: PosePerson, width: Int, height: Int, at time: Double) {
        let profile = Self.profile(person, width: width, height: height, pushup: pushup)
        // Retain invalid observations as breaks between candidate frames.
        samples.append(Sample(time: time, profile: profile))
    }

    private static func profile(_ person: PosePerson, width: Int, height: Int, pushup: Bool) -> Profile? {
        let names: [VNHumanBodyPoseObservation.JointName] = [
            .leftShoulder, .leftHip, .leftAnkle, .rightShoulder, .rightHip, .rightAnkle
        ]
        let p = names.compactMap { name -> CGPoint? in
            guard let joint = person.joints[name], joint.confidence >= 0.8,
                  ClipPoseReader.insideFrame(joint.location) else { return nil }
            // Vision's origin is at bottom left. Use displayed pixels, not
            // normalized coordinates, so portrait and landscape agree.
            return CGPoint(x: joint.location.x * CGFloat(width), y: (1 - joint.location.y) * CGFloat(height))
        }
        guard p.count == names.count else { return nil }
        func span(_ a: Int, _ b: Int) -> Double {
            hypot(Double(p[a].x - p[b].x), Double(p[a].y - p[b].y))
        }
        let left = span(0, 1), right = span(3, 4)
        let length = (left + right) / 2
        guard length >= 16, abs(left - right) <= 0.18 * length,
              (0..<3).allSatisfy({ span($0, $0 + 3) <= 0.38 * length }) else { return nil }
        func y(_ i: Int) -> Double { Double(p[i].y + p[i + 3].y) / 2 }
        var offset: Double?
        if pushup {
            func deviation(_ i: Int) -> Double? {
                let s = p[i], h = p[i + 1], a = p[i + 2]
                let dx = Double(a.x - s.x), dy = Double(a.y - s.y)
                guard abs(dx) > 1.3 * length, abs(dx) > abs(dy),
                      (min(s.x, a.x)...max(s.x, a.x)).contains(h.x) else { return nil }
                let cross = dx * Double(h.y - s.y) - dy * Double(h.x - s.x)
                return (dx < 0 ? -cross : cross) / (dx * dx + dy * dy)
            }
            guard let l = deviation(0), let r = deviation(3), abs(l - r) <= 0.03, l.sign == r.sign else { return nil }
            offset = abs(l) < abs(r) ? l : r
        }
        return Profile(shoulder: y(0), hip: y(1), ankle: y(2), length: length, offset: offset)
    }

    private func issue(_ p: Profile, base: Profile?, elapsed: Double) -> SideViewCue.Issue? {
        if pushup {
            guard let offset = p.offset, abs(offset) > 0.075 else { return nil }
            return offset > 0 ? .hipsLow : .hipsHigh
        }
        guard let base, elapsed > 0, elapsed <= 0.85,
              abs(base.ankle - p.ankle) < 0.06 * base.length,
              abs(p.length - base.length) < 0.12 * base.length else { return nil }
        let up = base.hip - p.hip, rise = base.shoulder - p.shoulder
        guard up > 0.17 * base.length, up - rise > 0.14 * base.length, rise < up * 0.55 else { return nil }
        return .hipsFirst
    }

    func firstCue(in review: MotionReview) -> SideViewCue? {
        guard !review.interrupted, review.stopReason == nil, !review.needsCoverageReview,
              review.hasUsableCoverage, let cycles = review.cycles, cycles.count == review.completions.count
        else { return nil }
        var cursor = 0
        for (index, cycle) in cycles.enumerated() {
            guard let bend = cycle.bendFrame, bend.hasVisiblePoints, bend.time > cycle.start,
                  bend.time < cycle.end, cycle.end == review.completions[index] else { continue }
            let start = pushup ? cycle.start : bend.time
            while cursor < samples.count && samples[cursor].time < start { cursor += 1 }
            guard cursor < samples.count else { break }
            let base = samples[cursor].time == bend.time ? samples[cursor].profile : nil
            var last: SideViewCue?
            while cursor < samples.count && samples[cursor].time < cycle.end {
                let sample = samples[cursor]
                cursor += 1
                guard sample.time > cycle.start, let profile = sample.profile,
                      let kind = issue(profile, base: base, elapsed: sample.time - bend.time)
                else { last = nil; continue }
                let cue = SideViewCue(issue: kind, index: index, time: sample.time)
                if let last, last.issue == kind, (0.08...0.21).contains(sample.time - last.time) { return cue }
                last = cue
            }
        }
        return nil
    }
}
