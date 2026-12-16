import SwiftUI

struct AnalysisProgressLine: View {
    let title: String
    let pace: AnalysisPace

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.subheadline.weight(.semibold))
                Spacer()
                Text(pace.percent).monospacedDigit().foregroundStyle(Ink.accent)
            }
            ProgressView(value: min(0.99, pace.fraction))
                .accessibilityLabel(title)
            TimelineView(.periodic(from: .now, by: 2)) { _ in
                let estimate = pace.estimate(at: ProcessInfo.processInfo.systemUptime)
                Text([estimate, "切到后台会暂停。返回后继续，若应用被系统回收则从选定起点重算。"].compactMap { $0 }.joined(separator: " · "))
                    .font(.footnote).foregroundStyle(Ink.muted)
            }
        }
    }
}

struct WorkoutVideoPanel: View {
    @EnvironmentObject private var store: FitnessStore
    let workoutID: UUID
    let report: WorkoutVideoReport
    @State private var onlyActions = false
    @State private var expanded = false
    @State private var selectedID: UUID?
    @State private var pendingSet: VideoSetRequest?

    var body: some View {
        let actionable = report.actionable
        let canFilter = !actionable.isEmpty && actionable.count < report.items.count
        let items = onlyActions && canFilter ? actionable : report.items
        let visible = expanded ? items : Array(items.prefix(2))
        Panel {
            Text("录像分析").font(.headline)
            Text(report.summary).font(.subheadline).foregroundStyle(Ink.muted)
                .accessibilityIdentifier("report.videoSummary")
            let pending = actionable.filter { $0.accounting.needsAction }.count
            if pending > 0 {
                Text("还有 \(pending) 段要确认怎么记组").font(.subheadline.weight(.medium))
                    .foregroundStyle(Ink.accent)
                    .accessibilityIdentifier("report.accountingSummary")
            }
            if let running = report.running {
                AnalysisProgressLine(title: "第 \(running.number) 段 · \(running.clip.station)", pace: store.analysisPace)
            }
            if canFilter {
                Toggle("只看待处理的 \(actionable.count) 段", isOn: $onlyActions)
                    .font(.subheadline)
                    .accessibilityIdentifier("report.needsAction")
            }
            ForEach(visible) { item in
                videoRow(item)
            }
            if items.count > 2 {
                Button(expanded ? "收起录像列表" : "展开其余 \(items.count - 2) 段") {
                    expanded.toggle()
                }.frame(minHeight: 44)
            }
            NavigationLink {
                ClipLibrary(workoutID: workoutID)
            } label: {
                Label(report.unsaved > 0 ? "查看 \(report.unsaved) 段待保存录像" : "管理本次录像",
                      systemImage: report.unsaved > 0 ? "exclamationmark.circle" : "film.stack")
                    .frame(minHeight: 44)
            }
        }
        // Keep navigation alive when verification removes the row from the filter.
        .navigationDestination(item: $selectedID) { id in
            if let clip = report.items.first(where: { $0.id == id })?.clip {
                if clip.recordedExerciseName != nil { ClipAnalysisView(clip: clip) }
                else { ClipPlayer(url: store.clipURL(clip)) }
            }
        }
        .sheet(item: $pendingSet) { request in
            NavigationStack { VideoSetEditor(context: request.context, count: request.count) }
        }
        .onChange(of: canFilter) { _, value in if !value { onlyActions = false } }
    }

    private func detail(_ item: WorkoutVideoReport.Item) -> String {
        let analysis = store.analysisLabel(for: item.clip)
        switch item.accounting {
        case .unavailable: return analysis
        case .unconfirmed:
            return item.phase == .complete ? analysis + " · 还没记组" : analysis
        case .zero: return "本人核对 0 次 · 不新增组"
        case .notRecorded(let count): return "本人核对 \(count) 次 · 还没记组"
        case .mismatch(let count, let recorded): return "本人核对 \(count) 次 · 训练里仍是 \(recorded) 次"
        case .recorded(let reps):
            let prefix = item.clip.confirmedRepetitions == nil || item.phase != .complete ? analysis : "本人核对"
            return "\(prefix) · 已记 \(reps) 次"
        }
    }

    @ViewBuilder
    private func videoRow(_ item: WorkoutVideoReport.Item) -> some View {
        let clip = item.clip
        let title = "第 \(item.number) 段 · \(clip.station)"
        Button { selectedID = clip.id } label: {
            ChoiceRow(title: title,
                      subtitle: detail(item),
                      icon: item.needsAction ? "exclamationmark.circle" : "play.circle")
        }.buttonStyle(.plain)
            .accessibilityIdentifier("report.clip.\(item.number)")
        if item.accounting.needsAction, let count = clip.confirmedRepetitions,
           let context = store.videoSetContext(for: clip.id), context.workoutID == workoutID {
            let request = VideoSetRequest(context: context, count: count)
            Button { pendingSet = request } label: {
                Label(request.title, systemImage: count == 0 ? "link" : "pencil.line")
                    .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
            }
            .accessibilityHint(title)
            .accessibilityIdentifier("report.record.\(item.number)")
        }
        if let target = item.reviewTarget {
            if let reason = clip.review?.stopReason {
                Text(reason.guidance).font(.footnote).foregroundStyle(Ink.muted)
            }
            NavigationLink(target.label) {
                ClipPlayer(url: store.clipURL(clip), startTime: target.time)
            }.accessibilityHint(title)
        } else if item.phase == .complete, let motion = clip.review,
                  let station = GymStation(rawValue: clip.station),
                  clip.confirmedRepetitions == nil || clip.confirmedRepetitions == motion.completions.count {
            if let tempo = motion.comparableTempo(confirmed: clip.confirmedRepetitions) {
                RepTempoLink(tempo: tempo, station: station, url: store.clipURL(clip),
                             isExcerpt: motion.startsMidClip || motion.requestedEnd != nil)
            }
            if !motion.needsCountCheck && !motion.bendHighlights.isEmpty {
                BendReviewLink(station: station, review: motion, url: store.clipURL(clip))
            }
        }
    }
}
