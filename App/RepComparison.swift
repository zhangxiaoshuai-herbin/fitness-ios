import Foundation

/// Compare two complete movements from one uninterrupted recording.
struct RepComparison {
    enum Reason: Equatable { case angle, duration, firstAndLast }

    struct Entry {
        let index: Int
        let cycle: ObservedCycle
        var duration: Double { cycle.end - cycle.start }

        // Align by elapsed time only. The first bend threshold is not a turning point.
        func time(at fraction: Double) -> Double {
            guard fraction > 0 else { return cycle.start } // Includes NaN.
            guard fraction < 1 else { return cycle.end }
            return min(cycle.end, cycle.start + duration * fraction)
        }

        var frame: BendFrame? {
            guard let frame = cycle.bendFrame, frame.hasVisiblePoints,
                  frame.angle > 0, frame.angle <= 105,
                  cycle.start < frame.time, frame.time < cycle.end else { return nil }
            if let request = frame.requestedTime {
                // A movie edit may put the decoded frame just before the request.
                // Drawing the overlay still requires matching its actual timestamp.
                guard request >= 0, abs(request - frame.time) <= 0.08 + 1.0 / 600 else { return nil }
            }
            // Normalized coordinates can rule out collapsed lines, but cannot
            // reproduce a pixel-space angle without the original aspect ratio.
            let p = frame.points
            let ax = p[0].x - p[1].x, ay = p[0].y - p[1].y
            let bx = p[2].x - p[1].x, by = p[2].y - p[1].y
            guard hypot(ax, ay) > 1.0 / 720, hypot(bx, by) > 1.0 / 720,
                  abs(ax * by - ay * bx) > 0.000_001 else { return nil }
            return frame
        }
    }

    let first: Entry
    let second: Entry
    let reason: Reason
    let angleDifference: Double?
    let breakdowns: [RepBreakdown]?
    var durationDifference: Double { abs(second.duration - first.duration) }
    var hasContrast: Bool { reason != .firstAndLast }

    init?(review: MotionReview, confirmed: Int?) {
        guard !review.startsMidClip, (review.requestedStart ?? 0) == 0, review.requestedEnd == nil,
              review.end < Double(Int64.max) / 600, review.visibleSamples >= review.completions.count,
              (review.longestJointGap ?? 0) >= 0,
              let tempo = review.comparableTempo(confirmed: confirmed) else { return nil }
        if let start = review.longestJointGapStart {
            guard let gap = review.longestJointGap, review.start <= start,
                  start + gap <= review.end + 0.000_001 else { return nil }
        }

        let entries = tempo.cycles.enumerated().map { Entry(index: $0.offset, cycle: $0.element) }
        let allFrames = entries.allSatisfy { $0.frame != nil }
        let splits = entries.compactMap { RepBreakdown(entry: $0) }
        breakdowns = splits.count == entries.count ? splits : nil
        let highlights = allFrames ? review.bendHighlights : []
        if highlights.count == 2 {
            reason = .angle
            first = entries[highlights[0].index]
            second = entries[highlights[1].index]
        } else if tempo.showsContrast {
            reason = .duration
            first = entries[min(tempo.shortestIndex, tempo.longestIndex)]
            second = entries[max(tempo.shortestIndex, tempo.longestIndex)]
        } else {
            reason = .firstAndLast
            first = entries[0]
            second = entries[entries.count - 1]
        }
        if allFrames, let lhs = first.frame, let rhs = second.frame {
            angleDifference = abs(rhs.angle - lhs.angle)
        } else {
            angleDifference = nil
        }
    }

    var title: String { "第 \(first.index + 1) 次和第 \(second.index + 1) 次" }

    // Compare only the two repetitions shown on screen. A different pair can
    // have the widest timing spread, especially when the angle drove selection.
    var splitSummary: String? {
        guard let breakdowns else { return nil }
        var sentences: [String] = []
        for part in [RepBreakdown.Part.approach, .returning] {
            let lhs = breakdowns[first.index].duration(for: part)
            let rhs = breakdowns[second.index].duration(for: part)
            let gap = abs(lhs - rhs)
            guard RepTempo.difference(lhs, rhs) == .clear else { continue }
            let (longer, shorter) = lhs > rhs ? (first, second) : (second, first)
            let seconds = String(format: "%.1f", gap)
            sentences.append("「\(part.rawValue)」这段，第 \(longer.index + 1) 次比第 \(shorter.index + 1) 次多用约 \(seconds) 秒。")
        }
        return sentences.isEmpty ? nil : sentences.joined()
    }

    var summary: String {
        switch reason {
        case .angle:
            guard let lhs = first.frame, let rhs = second.frame, let angleDifference else { return title }
            let direction = rhs.angle > lhs.angle ? "大" : "小"
            return "第 \(second.index + 1) 次弯曲时，画面里的关节夹角比第 \(first.index + 1) 次\(direction)约 \(Int(angleDifference.rounded()))°。"
        case .duration:
            let (longer, shorter) = first.duration > second.duration ? (first, second) : (second, first)
            let seconds = String(format: "%.1f", durationDifference)
            return "第 \(longer.index + 1) 次往返比第 \(shorter.index + 1) 次多用约 \(seconds) 秒。"
        case .firstAndLast:
            if RepTempo.difference(first.duration, second.duration) == .close {
                return "这两次往返用时接近。"
            }
            let a = String(format: "%.1f", first.duration)
            let b = String(format: "%.1f", second.duration)
            return "这两次往返分别用时约 \(a) 秒和 \(b) 秒。"
        }
    }

    var detail: String {
        switch reason {
        case .angle: "这两次定格的夹角相差最大。角度会受拍摄位置影响，回放时可以看一看动作轨迹。"
        case .duration: "选了用时最长和最短的两次。只算动作往返的时间，两次之间的休息不计入。"
        case .firstAndLast: "把第一遍和最后一遍放在一起，看看收尾时的动作和刚开始有什么不同。"
        }
    }
}

/// The observed still is a visual bookmark, not the bend threshold or a measured
/// change of direction. A split must leave two independently playable windows.
struct RepBreakdown {
    enum Part: String, CaseIterable {
        case whole = "整次"
        case approach = "到定格"
        case returning = "定格到回位"
    }

    static let minimumPlaybackDuration = 0.2
    private let start: Double
    private let still: Double
    private let end: Double

    fileprivate init?(entry: RepComparison.Entry) {
        let cycle = entry.cycle
        guard let frame = entry.frame, cycle.bent <= frame.time,
              frame.time - cycle.start >= Self.minimumPlaybackDuration,
              cycle.end - frame.time >= Self.minimumPlaybackDuration else { return nil }
        start = cycle.start
        still = frame.time
        end = cycle.end
    }

    func range(for part: Part) -> ClosedRange<Double> {
        switch part {
        case .whole: start...end
        case .approach: start...still
        case .returning: still...end
        }
    }

    func duration(for part: Part) -> Double {
        let window = range(for: part)
        return window.upperBound - window.lowerBound
    }
}
