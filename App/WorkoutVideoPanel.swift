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
    @State private var focusID: UUID?
    @State private var checking: WorkoutVideoReport.Item?
    @State private var pendingSet: VideoSetRequest?
    @State private var failedQuickSet: UUID?

    var body: some View {
        let queue = report.reviewQueue
        let suggestions = queue.filter { $0.suggestedCount != nil }.count
        let singleSuggestion = report.items.count == 1 && suggestions == 1 && report.unsaved == 0
        let canFilter = !queue.isEmpty && queue.count < report.items.count
        let filtering = onlyActions && canFilter
        let visible = filtering ? queue : (expanded ? report.items : Array(report.items.prefix(2)))
        let focus = filtering ? nil : WorkoutCoachFocus(report: report, workout: workoutID)
        if let focus {
            WorkoutFocusView(focus: focus) { focusID = $0 }
        }
        Panel {
            Text("录像分析").font(.headline)
            if !singleSuggestion {
                Text(report.summary).font(.subheadline).foregroundStyle(Ink.muted)
                    .accessibilityIdentifier("report.videoSummary")
            }
            if suggestions > 0 && !singleSuggestion {
                Text("\(suggestions) 段已自动计数，核对后可以记组。")
                    .font(.subheadline).foregroundStyle(Ink.accent)
                    .accessibilityIdentifier("report.suggestedSummary")
            }
            let pending = queue.filter { $0.accounting.needsAction }.count
            if pending > 0 {
                Text("还有 \(pending) 段要确认怎么记组").font(.subheadline.weight(.medium))
                    .foregroundStyle(Ink.accent)
                    .accessibilityIdentifier("report.accountingSummary")
            }
            if let running = report.running {
                AnalysisProgressLine(title: "第 \(running.number) 段 · \(running.clip.station)", pace: store.analysisPace)
            }
            if canFilter {
                Toggle("只看待处理的 \(queue.count) 段", isOn: $onlyActions)
                    .font(.subheadline)
                    .accessibilityIdentifier("report.needsAction")
            }
            ForEach(visible) { item in
                videoRow(item, featured: focus?.shows(item.id) == true)
            }
            if !filtering && report.items.count > 2 {
                Button(expanded ? "收起录像列表" : "展开其余 \(report.items.count - 2) 段") {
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
        .navigationDestination(item: $focusID) { id in
            if let item = report.items.first(where: { $0.id == id }),
               let moment = WorkoutCoachFocus.Moment(item, in: workoutID) {
                ClipPlayer(url: store.clipURL(moment.clip), startTime: moment.cue.time, cue: moment.cue)
                    .id(moment.cue.time)
            } else {
                Text("这段录像的结果有变化，请返回报告核对。")
            }
        }
        .navigationDestination(item: $selectedID) { id in
            if let clip = report.items.first(where: { $0.id == id })?.clip {
                if clip.recordedExerciseName != nil { ClipAnalysisView(clip: clip) }
                else { ClipPlayer(url: store.clipURL(clip)) }
            }
        }
        .sheet(item: $pendingSet) { request in
            NavigationStack { VideoSetEditor(context: request.context, count: request.count) }
        }
        .sheet(item: $checking) { item in
            ClipCountEditor(clip: item.clip, suggestion: item.suggestedCount, number: item.number)
        }
        .onChange(of: canFilter) { _, value in if !value { onlyActions = false } }
    }

    private func detail(_ item: WorkoutVideoReport.Item) -> String {
        let analysis = store.analysisLabel(for: item.clip)
        switch item.accounting {
        case .unavailable: return analysis
        case .invalidLink: return item.replayNotice ?? analysis
        case .unconfirmed:
            if let count = item.suggestedCount { return "自动识别 \(count) 次 · 还没记组" }
            return item.phase == .complete ? analysis + " · 还没记组" : analysis
        case .zero: return "本人核对 0 次 · 不新增组"
        case .notRecorded(let count): return "本人核对 \(count) 次 · 还没记组"
        case .mismatch(let count, let recorded): return "本人核对 \(count) 次 · 训练里仍是 \(recorded) 次"
        case .recorded(let reps):
            if item.showsAnalysisSeparately && item.clip.confirmedRepetitions == nil { return "已记 \(reps) 次" }
            let prefix = item.clip.confirmedRepetitions == nil ? analysis : "本人核对"
            return "\(prefix) · 已记 \(reps) 次"
        }
    }

    @ViewBuilder
    private func videoRow(_ item: WorkoutVideoReport.Item, featured: Bool) -> some View {
        let clip = item.clip
        let title = "第 \(item.number) 段 · \(clip.displayStation)"
        Button { selectedID = clip.id } label: {
            ChoiceRow(title: title,
                      subtitle: detail(item),
                      icon: item.needsAction ? "exclamationmark.circle" : "play.circle")
        }.buttonStyle(.plain)
            .accessibilityIdentifier("report.clip.\(item.number)")
        if item.showsAnalysisSeparately {
            Text(store.analysisLabel(for: clip))
                .font(.footnote).foregroundStyle(item.phase == .failed ? Ink.warning : Ink.muted)
                .accessibilityIdentifier("report.analysis.\(item.number)")
        }
        let coaching = RepCoaching(item: item)
        if !featured { RepCoachLink(cue: coaching, number: item.number, url: store.clipURL(clip)) }
        if let count = item.suggestedCount {
            let quick = store.quickSetContext(for: item)
            if let context = quick, context.workoutID == workoutID {
                Button("确认 \(count) 次，保存这组") {
                    failedQuickSet = store.saveQuickSet(clip, expecting: context) ? nil : clip.id
                }
                .buttonStyle(ActionButton())
                .accessibilityHint("\(context.exercise)，记入本次训练，重量可稍后补填")
                .accessibilityIdentifier("report.quickSet.\(item.number)")
                if failedQuickSet == clip.id {
                    Text("未保存。请检查原片和当前记录，再核对次数。")
                        .font(.footnote).foregroundStyle(Ink.warning)
                }
            }
            Button { checking = item } label: {
                Label(quick == nil ? "核对次数" : "改次数或只保存核对结果", systemImage: "pencil")
                    .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
            }
            .accessibilityHint(title)
            .accessibilityIdentifier("report.verify.\(item.number)")
        }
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
        } else if item.phase == .complete, let motion = item.currentReview,
                  let station = GymStation(rawValue: clip.station), let replay = item.replay {
            if let tempo = replay.tempo {
                RepTempoLink(tempo: tempo, station: station, url: store.clipURL(clip),
                             isExcerpt: replay.isExcerpt, comparison: replay.comparison, showsSummary: coaching == nil)
            }
            if replay.showsBends {
                BendReviewLink(station: station, review: motion, url: store.clipURL(clip))
            }
        }
    }
}
