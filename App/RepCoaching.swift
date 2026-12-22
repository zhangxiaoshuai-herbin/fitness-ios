import SwiftUI

struct RepCoaching {
    let exercise: String
    let index: Int
    let time: Double
    let observation: String
    let next: String
    private(set) var selfCheck = false
    var guidance: String { (selfCheck ? "下一组自查 · " : "下一组 · ") + next }

    init?(item: WorkoutVideoReport.Item) {
        guard item.phase == .complete, item.replayNotice == nil,
              let name = item.clip.recordedExerciseName,
              let station = GymStation(rawValue: item.clip.station),
              station == .airSquat || station == .rack || station == .pushup,
              let review = item.currentReview, !review.needsCountCheck,
              review.start >= 0, (review.requestedStart ?? 0) == 0, review.end < Double(Int64.max) / 600,
              review.visibleSamples <= review.samples, review.visibleSamples >= review.completions.count,
              review.validCycles, let cycles = review.cycles else { return nil }
        exercise = name
        let pushup = station == .pushup
        if let cue = review.sideViewCue {
            guard cycles.indices.contains(cue.index) else { return nil }
            let cycle = cycles[cue.index]
            guard let frame = RepComparison.Entry(index: cue.index, cycle: cycle).frame,
                  frame.time >= cycle.bent,
                  cue.time > cycle.start, cue.time < cycle.end else { return nil }
            index = cue.index
            time = cue.time
            let rep = "第 \(cue.index + 1) 次"
            switch cue.issue {
            case .hipsFirst:
                guard !pushup, cue.time > frame.time, cue.time - frame.time <= 0.85 else { return nil }
                observation = rep + cue.issue.finding
                next = station == .rack ? "脚踩稳，让肩上的杠和臀部一起升起。" : "脚踩稳，让胸口和臀部一起往上走。"
            case .hipsLow:
                guard pushup else { return nil }
                observation = rep + "，" + cue.issue.finding
                next = "收紧腹部和臀部，推起时让髋跟着胸口一起升起。"
            case .hipsHigh:
                guard pushup else { return nil }
                observation = rep + "，" + cue.issue.finding
                next = "臀部稍微放低，让肩、髋和脚踝排成一条线。"
            }
            return
        }

        // Older on-device reviews can still support comparisons. Do not
        // infer anything about trunk alignment from knee or elbow angles.
        let frames = cycles.enumerated().compactMap { index, cycle in
            RepComparison.Entry(index: index, cycle: cycle).frame
        }
        let bends = frames.count == cycles.count ? review.bendHighlights : []
        if bends.count == 2 {
            let shallow = bends[0].frame.angle > bends[1].frame.angle ? bends[0] : bends[1]
            let deep = shallow.index == bends[0].index ? bends[1] : bends[0]
            let degrees = Int((shallow.frame.angle - deep.frame.angle).rounded())
            index = shallow.index
            time = shallow.frame.time
            let joint = pushup ? "屈肘" : "屈膝"
            observation = "第 \(shallow.index + 1) 次比第 \(deep.index + 1) 次\(joint)少，画面里相差约 \(degrees)°。"
            next = pushup ? "保持身体成一条线，试着每次下放到相近的高度。" : "脚踩稳，在能控制的范围里，每次蹲到相近的高度。"
            return
        }
        let durations = cycles.map { $0.end - $0.start }
        guard let shortest = durations.min(), let longest = durations.max() else { return nil }
        if longest - shortest >= max(0.45, shortest * 0.25) {
            guard let slow = durations.firstIndex(of: longest), let fast = durations.firstIndex(of: shortest),
                  let bend = RepComparison.Entry(index: slow, cycle: cycles[slow]).frame else { return nil }
            index = slow
            time = bend.time
            let delta = (longest - shortest).formatted(.number.precision(.fractionLength(1)))
            observation = "第 \(slow + 1) 次比第 \(fast + 1) 次慢了 \(delta) 秒。"
            next = "如果没有刻意停顿，试着让每次动作的节奏接近。"
            return
        }

        guard frames.count == cycles.count, frames.count >= 2, let last = frames.last,
              let low = frames.map(\.angle).min(), let high = frames.map(\.angle).max() else { return nil }
        index = frames.count - 1
        time = last.time
        selfCheck = true
        let part = pushup ? "肘" : "膝"
        let gap = (high - low).rounded()
        let amount = gap < 1 ? "不到 1°" : "约 \(Int(gap))°"
        observation = "这 \(frames.count) 次动作在最低点的\(part)关节夹角，画面里最大相差\(amount)。"
        switch station {
        case .airSquat: next = "起身时，胸口和臀部能一起往上走吗？"
        case .rack: next = "起身时，肩上的杠和臀部能一起升起吗？"
        case .pushup: next = "下放和推起时，肩、髋和脚踝能保持在一条线上吗？"
        default: return nil
        }
    }
}

extension SideViewCue.Issue {
    var finding: String {
        switch self {
        case .hipsFirst: "起身时，臀部先抬了，肩膀没跟上。"
        case .hipsLow: "髋部低于肩和脚踝的连线。"
        case .hipsHigh: "臀部高于肩和脚踝的连线。"
        }
    }
}

struct RepCoachLink: View {
    let cue: RepCoaching?
    let number: Int
    let url: URL

    var body: some View {
        if let cue {
            VStack(alignment: .leading, spacing: 6) {
                Text(cue.observation).font(.subheadline.weight(.semibold))
                    .accessibilityIdentifier("coach.observation")
                Text(cue.guidance).font(.subheadline).foregroundStyle(Ink.muted)
                NavigationLink {
                    ClipPlayer(url: url, startTime: cue.time, cue: cue)
                } label: {
                    Label("回看第 \(cue.index + 1) 次", systemImage: "play.circle")
                        .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                }
                .accessibilityIdentifier("coach.jump.\(number)")
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 12)
            .overlay(alignment: .leading) { Capsule().fill(Ink.accent).frame(width: 3) }
        }
    }
}
