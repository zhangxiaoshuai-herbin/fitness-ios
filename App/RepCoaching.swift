import SwiftUI

struct RepCoaching {
    let index: Int
    let time: Double
    let observation: String
    let next: String

    init?(item: WorkoutVideoReport.Item) {
        guard item.phase == .complete, item.replayNotice == nil,
              let station = GymStation(rawValue: item.clip.station),
              station == .airSquat || station == .rack || station == .pushup,
              let review = item.currentReview, !review.needsCountCheck,
              review.start >= 0, review.end.isFinite, review.visibleSamples <= review.samples,
              review.validCycles, let cycles = review.cycles else { return nil }
        let pushup = station == .pushup
        if let cue = review.sideViewCue {
            guard cycles.indices.contains(cue.index) else { return nil }
            let cycle = cycles[cue.index]
            guard let frame = cycle.bendFrame, frame.hasVisiblePoints, (0...105).contains(frame.angle),
                  frame.time > cycle.start, frame.time < cycle.end,
                  cue.time > cycle.start, cue.time < cycle.end else { return nil }
            index = cue.index
            time = cue.time
            let rep = "第 \(cue.index + 1) 次"
            switch cue.issue {
            case .hipsFirst:
                guard !pushup, cue.time > frame.time, cue.time - frame.time <= 0.85 else { return nil }
                observation = rep + "起身时，臀部先抬了，肩膀没跟上。"
                next = station == .rack ? "脚踩稳，让肩上的杠和臀部一起升起。" : "脚踩稳，让胸口和臀部一起往上走。"
            case .hipsLow:
                guard pushup else { return nil }
                observation = rep + "，髋部低于肩和脚踝的连线。"
                next = "收紧腹部和臀部，推起时让髋跟着胸口一起升起。"
            case .hipsHigh:
                guard pushup else { return nil }
                observation = rep + "，臀部高于肩和脚踝的连线。"
                next = "臀部稍微放低，让肩、髋和脚踝排成一条线。"
            }
            return
        }

        // Older on-device reviews can still support comparisons. Do not
        // infer anything about trunk alignment from knee or elbow angles.
        let bends = review.bendHighlights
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
        guard let shortest = durations.min(), let longest = durations.max(),
              longest - shortest >= max(0.45, shortest * 0.25),
              let slow = durations.firstIndex(of: longest), let fast = durations.firstIndex(of: shortest),
              let bend = cycles[slow].bendFrame, bend.hasVisiblePoints,
              bend.time > cycles[slow].start, bend.time < cycles[slow].end else { return nil }
        index = slow
        time = bend.time
        let delta = (longest - shortest).formatted(.number.precision(.fractionLength(1)))
        observation = "第 \(slow + 1) 次比第 \(fast + 1) 次慢了 \(delta) 秒。"
        next = "如果没有刻意停顿，试着保持前几次的节奏。"
    }
}

struct RepCoachLink: View {
    let item: WorkoutVideoReport.Item
    let url: URL

    var body: some View {
        if let cue = RepCoaching(item: item) {
            VStack(alignment: .leading, spacing: 6) {
                Text(cue.observation).font(.subheadline.weight(.semibold))
                    .accessibilityIdentifier("coach.observation")
                Text("下一组 · " + cue.next).font(.subheadline).foregroundStyle(Ink.muted)
                NavigationLink {
                    ClipPlayer(url: url, startTime: cue.time, cue: cue)
                } label: {
                    Label("回看第 \(cue.index + 1) 次", systemImage: "play.circle")
                        .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                }
                .accessibilityIdentifier("coach.jump.\(item.number)")
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 12)
            .overlay(alignment: .leading) { Capsule().fill(Ink.accent).frame(width: 3) }
        }
    }
}
