import Foundation
import SwiftUI

/// Only the latest finish in this app process. Absolute times, footage, body
/// points and account data never leave this object or enter the saved report.
struct ReportWait: Equatable {
    enum Video: Equatable {
        case alreadySaved, waiting, saved(Double), stopped
    }

    let workout: UUID
    private let start: Double
    let write: Double
    private(set) var summary: Double?
    private(set) var videos: [UUID: Video] = [:]
    private(set) var leftForeground = false

    init?(workout: UUID, start: Double, saved: Double, report: WorkoutVideoReport) {
        guard start.isFinite, start >= 0, saved.isFinite, saved >= start else { return nil }
        self.workout = workout
        self.start = start
        write = saved - start
        for item in report.items where item.clip.workoutID == workout && item.clip.canAnalyze {
            switch item.phase {
            case .running, .queued: videos[item.id] = .waiting
            case .complete, .check:
                if item.currentReview != nil { videos[item.id] = .alreadySaved }
            default: break
            }
        }
    }

    mutating func showSummary(at now: Double) {
        guard !leftForeground, summary == nil, now.isFinite, now - start >= write else { return }
        summary = now - start
    }

    mutating func finishVideo(_ id: UUID, at now: Double?) {
        guard videos[id] == .waiting else { return }
        if let now, now.isFinite, now - start >= write, !leftForeground {
            videos[id] = .saved(now - start)
        } else {
            videos[id] = .stopped
        }
    }

    mutating func interrupt() {
        guard !leftForeground else { return }
        leftForeground = true
        for id in Array(videos.keys) where videos[id] == .waiting { videos[id] = .stopped }
    }

    mutating func remove(_ ids: Set<UUID>) {
        for id in ids { videos[id] = nil }
    }

    static func seconds(_ value: Double) -> String {
        value < 0.01 ? "不到 0.01 秒" : String(format: "%.2f 秒", value)
    }
}

struct ReportWaitDetails: View {
    let wait: ReportWait
    let videos: WorkoutVideoReport
    @State private var expanded = false

    var body: some View {
        Button { expanded.toggle() } label: {
            HStack {
                Label("这次报告用了多久", systemImage: "stopwatch")
                Spacer()
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
            }
            .font(.subheadline).foregroundStyle(Ink.muted)
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("这次报告用了多久")
        .accessibilityValue(expanded ? "已展开" : "已收起")
        .accessibilityIdentifier("report.wait")
        if expanded {
            VStack(alignment: .leading, spacing: 12) {
                timeRow("训练记录已保存", ReportWait.seconds(wait.write))
                if let summary = wait.summary {
                    timeRow("训练摘要就绪", ReportWait.seconds(summary))
                        .accessibilityIdentifier("report.readyTime")
                }
                ForEach(videos.items.reversed()) { item in
                    if let result = wait.videos[item.id] {
                        timeRow("第 \(item.number) 段 · \(item.clip.displayStation)", label(result))
                    }
                }
                Text("从点「结束训练」开始，分别计到记录保存、摘要准备显示、每段录像的分析结果保存。各项用时不用相加。")
                if !wait.videos.isEmpty {
                    Text("只看结束时已有结果或正在处理的录像，含排队时间。离开前台就停止计时。")
                }
                Text("只在本次打开 App 时保留最近一场的用时。")
            }
            .font(.footnote).foregroundStyle(Ink.muted)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 12)
        }
    }

    private func timeRow(_ title: String, _ value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack { Text(title).fixedSize(); Spacer(); Text(value).fixedSize() }
            VStack(alignment: .leading) { Text(title); Text(value) }
        }
        .monospacedDigit().foregroundStyle(Ink.text)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title + "，" + value)
    }

    private func label(_ result: ReportWait.Video) -> String {
        switch result {
        case .alreadySaved: "结束时已有结果"
        case .waiting: "还在等结果"
        case .saved(let seconds): ReportWait.seconds(seconds)
        case .stopped: "未测完"
        }
    }
}
