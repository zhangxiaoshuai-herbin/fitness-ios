import Foundation
import SwiftUI

/// A report describes the recording window. This app does not know when
/// someone left the gym, rested or paused between sets.
struct SessionRecap {
    let duration: String?
    let timed: String?
    let isOvernight: Bool
    let withLoad: Int

    init(_ log: WorkoutLog, calendar: Calendar = .current) {
        let seconds = log.activitySeconds + log.activityMinutes * 60
        timed = seconds > 0 ? Self.clock(seconds) : nil
        withLoad = log.sets.filter { $0.unit == "次" && ($0.kilograms ?? 0) > 0 }.count
        guard let end = log.finishedAt, end > log.date else {
            duration = nil
            isOvernight = false
            return
        }
        isOvernight = !calendar.isDate(log.date, inSameDayAs: end)
        let interval = end.timeIntervalSince(log.date)
        // An abandoned draft may span days. Do not present that as exercise time.
        if interval >= 86400 { duration = nil }
        else if interval < 60 { duration = "不到 1 分钟" }
        else { duration = Self.clock(Int(interval / 60) * 60) }
    }

    static func clock(_ seconds: Int) -> String {
        let pieces = [(seconds / 3600, "小时"), (seconds % 3600 / 60, "分"), (seconds % 60, "秒")]
        return pieces.compactMap { value, suffix in
            value > 0 ? "\(value) \(suffix)" : nil
        }.joined(separator: " ")
    }
}

/// Keep comparisons off the main actor. Video progress must not invalidate
/// history or delay the recap, and a correction cannot reuse an old result.
actor SessionReviewCache {
    struct Source: Equatable {
        let log: WorkoutLog
        let history: [WorkoutLog]
    }

    struct Snapshot {
        let source: Source
        let review: TrainingReview
        let sets: [TrainingReview.Action: [SetRecord]]
        let remaining: TrainingSession?
    }

    private var cached: Snapshot?

    func snapshot(log: WorkoutLog, history: [WorkoutLog]) -> Snapshot {
        let source = Source(log: log, history: history)
        if let cached, cached.source == source { return cached }
        let result = Snapshot(source: source, review: TrainingReview(log: log, history: history),
                              sets: Dictionary(grouping: log.sets) { TrainingReview.Action($0.exercise, $0.unit) },
                              remaining: log.unrecordedSession)
        cached = result
        return result
    }
}

struct SessionRecapCard: View {
    let log: WorkoutLog
    let clips: Int
    @Environment(\.dynamicTypeSize) private var textSize

    private let paper = Color(red: 0.93, green: 0.90, blue: 0.82)
    private let pen = Color(red: 0.19, green: 0.20, blue: 0.14)
    private let pencil = Color(red: 0.34, green: 0.34, blue: 0.27)

    var body: some View {
        let recap = SessionRecap(log)
        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(TodayView.dateLabel(log.date)).font(.subheadline).foregroundStyle(pencil)
                    Text(log.name).font(.title.bold()).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 6)
                if !textSize.isAccessibilitySize {
                    DiaryCheck().stroke(Color(red: 0.24, green: 0.39, blue: 0.21),
                                        style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
                        .frame(width: 52, height: 48).rotationEffect(.degrees(-8))
                        .accessibilityHidden(true)
                }
            }
            if let duration = recap.duration {
                Text((recap.isOvernight ? "跨日 " : "从开始到结束 ") + duration + "（含中途休息）")
                    .font(.footnote).foregroundStyle(pencil)
                    .accessibilityIdentifier("report.duration")
            } else if recap.isOvernight, let end = log.finishedAt {
                Text("跨日记录，" + TodayView.dateLabel(end) + " 结束")
                    .font(.footnote).foregroundStyle(pencil)
            }
            if !log.sets.isEmpty {
                let facts = figures(recap)
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(facts.indices, id: \.self) { index in
                            figure(facts[index].0, facts[index].1).fixedSize()
                            if index < facts.count - 1 { Spacer(minLength: 0) }
                        }
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: textSize.isAccessibilitySize ? 170 : 120),
                                                spacing: 8, alignment: .leading)], alignment: .leading, spacing: 12) {
                        ForEach(facts.indices, id: \.self) { index in
                            figure(facts[index].0, facts[index].1)
                        }
                    }
                }
                Rectangle().fill(pen.opacity(0.2)).frame(height: 1)
                Text(sourceLine(recap)).font(.footnote).foregroundStyle(pencil).lineSpacing(3)
            } else {
                Text(clips > 0 ? "留了 \(clips) 段录像，还没记组。核对后可以把次数记进这份报告。" : "这次没有记组。")
                    .font(.subheadline).lineSpacing(3)
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(pen)
        .background(paper, in: RoundedRectangle(cornerRadius: 19, style: .continuous))
    }

    private func figures(_ recap: SessionRecap) -> [(String, String)] {
        var items = [("\(log.sets.count)", "已记组数")]
        if log.repetitions > 0 { items.append(("\(log.repetitions)", "总次数")) }
        if let timed = recap.timed { items.append((timed, "计时动作")) }
        if log.weightedVolume > 0 {
            items.append((log.weightedVolume.formatted(.number.precision(.fractionLength(0...2))), "容量 kg"))
        }
        return items
    }

    private func sourceLine(_ recap: SessionRecap) -> String {
        let verified = log.sets.filter { $0.videoClipID != nil }.count
        var pieces: [String] = []
        if recap.withLoad > 0 { pieces.append("容量只算了有负重的 \(recap.withLoad) 组") }
        if verified > 0 { pieces.append("\(verified) 组从录像记入") }
        if clips > 0 { pieces.append("本机录像 \(clips) 段") }
        return pieces.isEmpty ? "根据手动记录汇总" : pieces.joined(separator: " · ")
    }

    private func figure(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value).font(.system(.title2, design: .rounded, weight: .bold))
                .monospacedDigit().lineLimit(2).minimumScaleFactor(0.74)
            Text(label).font(.subheadline).foregroundStyle(pencil)
        }.accessibilityElement(children: .combine)
    }
}

private struct DiaryCheck: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 37, y: 7))
        p.addCurve(to: CGPoint(x: 5, y: 28), control1: CGPoint(x: 17, y: -2), control2: CGPoint(x: 3, y: 14))
        p.addCurve(to: CGPoint(x: 44, y: 21), control1: CGPoint(x: 8, y: 53), control2: CGPoint(x: 46, y: 43))
        p.move(to: CGPoint(x: 15, y: 22))
        p.addQuadCurve(to: CGPoint(x: 23, y: 32), control: CGPoint(x: 18, y: 24))
        p.addQuadCurve(to: CGPoint(x: 49, y: 4), control: CGPoint(x: 34, y: 17))
        return p
    }
}
