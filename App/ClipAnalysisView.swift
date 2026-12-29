import AVFoundation
import SwiftUI

struct ClipAnalysisView: View {
    @EnvironmentObject private var store: FitnessStore
    let clip: TrainingClip
    var precedingClipID: UUID? = nil
    @State private var selectionDraft: ClipSelectionDraft?
    private var analyzing: Bool { store.analyzingClip == clip.id }
    private var queuePosition: Int? { store.queuedAnalysisPosition(for: clip.id) }
    @State private var checking: TrainingClip?
    @State private var pendingSet: VideoSetRequest?
    @State private var failedDraftSave = false
    var body: some View {
        if let item = store.videoReportItem(for: clip.id) {
            analysisScreen(item)
        } else {
            ContentUnavailableView("录像已移除", systemImage: "film")
        }
    }

    private func analysisTime(_ seconds: Double) -> some View {
        var label = "本机分析用时 " + seconds.formatted(.number.precision(.fractionLength(1))) + " 秒"
        #if DEBUG && targetEnvironment(simulator)
        if CaptureReceipt.testMovie != nil, ProcessInfo.processInfo.environment["FITNESS_UI_TEST_PHOTO"] == "1" {
            label = "模拟器测试 · 使用 Mac 识别的样片关节点"
        }
        #endif
        return Text(label).font(.footnote).foregroundStyle(Ink.muted)
    }

    private func analysisScreen(_ item: WorkoutVideoReport.Item) -> some View {
        let current = item.clip
        let confirmed = current.confirmedRepetitions
        let failure = current.analysisFailure
        let review = current.review
        let draftSet = store.draftVideoSet(for: item)
        return Screen {
            if let review = item.currentReview {
                Panel {
                    let replay = item.replay
                    Text(current.countingHeadline ?? review.headline).font(.title2.bold())
                        .accessibilityIdentifier("clip.countingHeadline")
                    Text("片段 \(stamp(review.start))–\(stamp(review.end)) · 关节可见 \(review.visibleSamples)/\(review.samples) 帧")
                        .font(.footnote).foregroundStyle(Ink.muted)
                    trackingStatus(review)
                    if review.startsMidClip {
                        Text("片头至 \(stamp(review.start)) 未参与分析，核对整组次数时可从片头回看。")
                            .font(.footnote).foregroundStyle(Ink.muted)
                    }
                    if let cutoff = review.requestedEnd {
                        NavigationLink("从 \(stamp(cutoff)) 附近回看片尾") {
                            ClipPlayer(url: store.clipURL(clip), startTime: max(0, cutoff - 1))
                        }
                        Text("所选终点之后未参与分析。原片和已核对的训练记录都保留。")
                            .font(.footnote).foregroundStyle(Ink.muted)
                    }
                    if let time = review.unconfirmedBendTime {
                        Text("\(stamp(time)) 附近只有一帧显示明显弯曲，未计入次数。请回看确认。")
                            .font(.footnote).foregroundStyle(Ink.warning)
                    }
                    if let gap = review.jointGapRange {
                        Text("关节连续不清的最长片段 · \(stamp(gap.lowerBound))–\(stamp(gap.upperBound))")
                            .font(.footnote).foregroundStyle(Ink.warning)
                    } else if review.needsCoverageReview && !review.hasTrackingGaps && review.unconfirmedBendTime == nil {
                        Text("部分画面中关节位置不清，自动次数只覆盖能确认的往返。可回看整组并保存自己核对的次数。")
                            .font(.footnote).foregroundStyle(Ink.warning)
                    }
                    if let seconds = review.processingSeconds {
                        analysisTime(seconds)
                    }
                    if let draftSet {
                        draftActions(draftSet)
                    } else if let confirmed, let linked = store.videoSetContext(for: current.id)?.linked,
                              confirmed == linked.reps, current.workoutID == store.data.workoutDraft?.id {
                        Label("已记入本次训练 · " + recordLabel(linked), systemImage: "checkmark.circle.fill")
                            .foregroundStyle(Ink.accent).accessibilityIdentifier("clip.draftRecorded")
                    }
                    let coaching = RepCoaching(item: item)
                    RepCoachLink(cue: coaching, number: item.number, url: store.clipURL(current))
                    if let station = GymStation(rawValue: current.station), let replay {
                        if let tempo = replay.tempo {
                            RepTempoLink(tempo: tempo, station: station, url: store.clipURL(current),
                                         isExcerpt: replay.isExcerpt, comparison: replay.comparison, showsSummary: coaching == nil)
                        }
                        if replay.showsBends {
                            BendReviewLink(station: station, review: review, url: store.clipURL(current))
                        }
                    } else if let notice = item.replayNotice {
                        Text(notice).font(.footnote).foregroundStyle(Ink.muted)
                    }
                    if !review.hasUsableCoverage {
                        if let station = GymStation(rawValue: clip.station) {
                            Text(station.guide)
                                .font(.subheadline)
                        }
                    }
                    if review.hasUsableCoverage && !review.completions.isEmpty && replay?.tempo == nil {
                        DisclosureGroup("回看自动识别的 \(review.completions.count) 次动作") {
                            ForEach(review.completions.indices, id: \.self) { index in
                                let time = review.completions[index]
                                NavigationLink {
                                    ClipPlayer(url: store.clipURL(clip), startTime: review.playbackStart(for: index))
                                } label: {
                                    HStack {
                                        Label("第 \(index + 1) 次", systemImage: "play.circle")
                                        Spacer()
                                        if let cycles = review.cycles, cycles.indices.contains(index) {
                                            Text(stamp(cycles[index].start) + "–" + stamp(time)).monospacedDigit()
                                        } else { Text(stamp(time)).monospacedDigit() }
                                    }.frame(minHeight: 44)
                                }
                            }
                        }
                    }
                    if review.interrupted || (!review.hasTrackingGaps && review.needsCountCheck) {
                        NavigationLink(review.reviewLink.label) {
                            ClipPlayer(url: store.clipURL(clip), startTime: review.reviewLink.time)
                        }
                    }
                }
            } else if review != nil {
                Text(item.phase == .failed ? "上一次的分析已保留，这次分析没有成功。" : "上一次的分析已保留，当前分析还未完成。")
                    .font(.footnote).foregroundStyle(Ink.muted)
            }
            if let warning = store.analysisFailures[clip.id] ?? failure?.message {
                Text(warning).foregroundStyle(Ink.warning)
                if let review, review.canResumeTracking, current.pendingAnalysis == nil && current.canAnalyze {
                    Button("从上次的中断处重新选人") { selectionDraft = ClipSelectionDraft(continuing: review) }
                        .buttonStyle(ActionButton(prominent: false)).accessibilityIdentifier("clip.resumeTracking")
                }
            }
            Panel {
                if let confirmed { Text("本人核对 · \(confirmed) 次").font(.headline) }
                NavigationLink("回看整段录像") { ClipPlayer(url: store.clipURL(clip), startTime: 0) }
                if draftSet == nil {
                    Button(confirmed == nil ? "手动核对本段次数" : "修改核对次数") {
                        checking = current
                    }
                }
                if let confirmed, let context = store.videoSetContext(for: clip.id) {
                    if let linked = context.linked, linked.reps == confirmed {
                        if item.currentReview == nil || context.workoutID != store.data.workoutDraft?.id {
                            Label("已计入本次训练 · \(linked.reps) 次", systemImage: "checkmark.circle")
                                .font(.footnote).foregroundStyle(Ink.muted)
                        }
                    } else if confirmed > 0 || context.linked != nil {
                        if let linked = context.linked {
                            Text("训练里这组仍是 \(linked.reps) 次。").font(.footnote).foregroundStyle(Ink.muted)
                        }
                        let request = VideoSetRequest(context: context, count: confirmed)
                        Button(request.title) { pendingSet = request }
                            .accessibilityIdentifier("videoSet.open")
                    }
                }
            }
            if analyzing {
                AnalysisProgressLine(title: "正在分析", pace: store.analysisPace)
                Button("取消分析") { store.cancelAnalysis(for: clip.id) }.buttonStyle(ActionButton(prominent: false))
            } else if let queuePosition {
                Text("等候分析 · 排在第 \(queuePosition) 段").font(.headline)
                Button("移出分析队列") { store.cancelAnalysis(for: clip.id) }.buttonStyle(ActionButton(prominent: false))
            } else if current.pendingAnalysis != nil {
                Text("已保留选中的训练者和片段，等待恢复分析。")
                    .font(.subheadline).foregroundStyle(Ink.muted)
                Button("取消原分析，重新选人") { store.cancelAnalysis(for: clip.id) }
                    .buttonStyle(ActionButton(prominent: false))
                    .accessibilityIdentifier("clip.cancelPending")
            } else if let retry = failure?.retrySelection {
                Button(retry.resumeAfter == nil ? "从上次选定的画面重试" : "从上次选定的位置接着分析") {
                    store.retryAnalysis(for: clip.id)
                }.buttonStyle(ActionButton())
                if retry.resumeAfter == nil {
                    Button("重选范围和训练者") { selectionDraft = ClipSelectionDraft(window: retry.window) }
                        .buttonStyle(ActionButton(prominent: false))
                }
            } else if clip.canAnalyze && review == nil {
                if clip.isLegPress {
                    Button("尝试侧拍计次") { selectionDraft = ClipSelectionDraft() }
                        .buttonStyle(ActionButton(prominent: false))
                        .accessibilityIdentifier("clip.tryLegPress")
                    Text("仅适用于正侧面拍摄的斜轨腿举。核对次数和已记的组不会被改写。")
                        .font(.footnote).foregroundStyle(Ink.muted)
                } else {
                    ClipSelectionPanel(clip: current, draft: ClipSelectionDraft()) {}
                }
            } else if clip.canAnalyze, let review {
                Button("重新选段分析") {
                    selectionDraft = ClipSelectionDraft(window: ClipWindow(start: review.requestedStart ?? 0,
                                                                            end: review.requestedEnd))
                }.buttonStyle(ActionButton(prominent: false))
            }
        }.navigationTitle(clip.canAnalyze && !clip.isLegPress ? "训练录像分析" : "训练录像")
        .sheet(item: $selectionDraft) { draft in
            NavigationStack {
                Screen {
                    ClipSelectionPanel(clip: current, draft: draft) { selectionDraft = nil }
                    if draft.earlier == nil && review != nil {
                        Text("新分析成功后会替换原来的自动结果。手动核对次数和训练记录不变。")
                            .font(.footnote).foregroundStyle(Ink.muted)
                    }
                }
                .navigationTitle(draft.earlier != nil ? "中断后继续" : (clip.isLegPress ? "腿举侧拍计次" : "重新选段分析"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { selectionDraft = nil }.accessibilityIdentifier("clip.cancelSelection")
                    }
                }
            }
        }
        .sheet(item: $checking) { snapshot in
            ClipCountEditor(clip: snapshot,
                            suggestion: current == snapshot ? (draftSet == nil ? item.editorSuggestion : draftSet?.suggestion) : nil,
                            draftSet: current == snapshot ? draftSet : nil,
                            previousWeight: current == snapshot ? draftSet.flatMap {
                                store.previousVideoWeight(for: $0, after: precedingClipID)
                            } : nil)
        }
        .sheet(item: $pendingSet) { request in
            NavigationStack { VideoSetEditor(context: request.context, count: request.count) }
        }
    }

    @ViewBuilder private func draftActions(_ offer: FitnessStore.DraftVideoSet) -> some View {
        let previous = store.previousVideoWeight(for: offer, after: precedingClipID)
        if let count = offer.suggestion {
            let title = previous.map {
                "沿用上组 \($0.formatted(.number.grouping(.never))) kg，记 \(count) 次"
            } ?? "确认 \(count) 次，保存这组"
            Button(title) {
                failedDraftSave = !store.confirmDraftVideoSet(offer, after: precedingClipID, displayedWeight: previous)
            }
            .buttonStyle(ActionButton())
            .accessibilityHint(offer.context.exercise + (previous == nil ? "，保存到本次训练，重量留空" : "，按上组重量保存到本次训练"))
            .accessibilityIdentifier("clip.draftSave")
        }
        Button(offer.suggestion == nil ? "手动核对本段次数" : (previous == nil ? "改次数或填重量" : "改次数或重量")) {
            checking = offer.clip
        }
        .frame(minHeight: 44).accessibilityIdentifier("clip.draftEdit")
        if failedDraftSave {
            Text("这组没保存。请检查原片和当前训练，再核对一次。")
                .font(.footnote).foregroundStyle(Ink.warning)
        }
    }

    @ViewBuilder private func trackingStatus(_ review: MotionReview) -> some View {
        if let reason = review.stopReason {
            Text(reason.guidance)
        } else if review.interrupted {
            Text("跟踪到最后一次确认的位置。可回看中断处核对次数。")
        } else if !review.hasTrackingGaps {
            Text("已分析至片段结尾。可回看录像核对次数。")
        }
        if review.canResumeTracking && clip.canAnalyze {
            Button("从中断处重新选人") { selectionDraft = ClipSelectionDraft(continuing: review) }
                .buttonStyle(ActionButton()).accessibilityIdentifier("clip.resumeTracking")
        }
        if let gaps = review.skippedRanges, !gaps.isEmpty {
            Text("以下时段没有计次。请回看后核对整组，训练里原有的记录不会自动更改。")
                .font(.subheadline).foregroundStyle(Ink.warning)
            ForEach(gaps.indices, id: \.self) { index in
                let gap = gaps[index]
                NavigationLink {
                    ClipPlayer(url: store.clipURL(clip), startTime: max(review.start, gap.start - 1))
                } label: {
                    Label("回看 \(stamp(gap.start)) 至 \(stamp(gap.end))", systemImage: "play.circle")
                        .monospacedDigit().frame(minHeight: 44)
                }.accessibilityIdentifier("clip.gap.\(index)")
            }
        }
    }

    private func stamp(_ t: Double) -> String { String(format: "%d:%05.2f", Int(t)/60, t.truncatingRemainder(dividingBy: 60)) }
}

/// The clip-only choice never writes a set. A separate, explicit action
/// is available when there is exactly one active workout destination.
struct ClipCountEditor: View {
    @EnvironmentObject private var store: FitnessStore
    @Environment(\.dismiss) private var dismiss
    let clip: TrainingClip
    let number: Int?
    let showsPlayback: Bool
    @State private var enteredCount: String
    @State private var initialSuggestion: Int?
    @State private var draftSet: FitnessStore.DraftVideoSet?
    @State private var weight = ""
    @State private var issue: String?

    init(clip: TrainingClip, suggestion: Int?, number: Int? = nil, showsPlayback: Bool = false,
         draftSet: FitnessStore.DraftVideoSet? = nil, previousWeight: Double? = nil) {
        _draftSet = State(initialValue: draftSet)
        _weight = State(initialValue: previousWeight.map {
            $0.formatted(.number.locale(Locale(identifier: "en_US")).grouping(.never))
        } ?? "")
        self.showsPlayback = showsPlayback || number != nil
        self.clip = clip
        self.number = number
        _initialSuggestion = State(initialValue: suggestion)
        _enteredCount = State(initialValue: (clip.confirmedRepetitions ?? suggestion).map { String($0) } ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                if showsPlayback {
                    Section(number.map { "第 \($0) 段 · \(clip.station)" } ?? clip.station) {
                        NavigationLink("回看整段录像") { ClipPlayer(url: store.clipURL(clip), startTime: 0) }
                    }
                }
                TextField("实际完成次数", text: $enteredCount).keyboardType(.numberPad)
                if let draftSet {
                    TextField("重量（kg，选填）", text: $weight).keyboardType(.decimalPad)
                        .accessibilityIdentifier("clip.draftWeight")
                    Button("保存并计入本次训练") {
                        guard let count = Int(enteredCount) else { return }
                        if store.saveDraftVideoSet(draftSet, count: count, kilograms: MeasurementInput.value(weight)) {
                            dismiss()
                        } else {
                            issue = store.storageError ?? "训练或录像有变化，未记组。请返回后再试。"
                        }
                    }
                    .disabled(Int(enteredCount).map { !(1...999).contains($0) } ?? true ||
                              MeasurementInput.invalid(weight, range: 0...1000))
                    .accessibilityIdentifier("clip.draftSaveEdited")
                    Text("只保存次数时，不会记组或保存重量。").font(.footnote)
                } else {
                    Text("核对结果先保存在录像里，按需计入这次训练。").font(.footnote)
                }
                Button(draftSet == nil ? "保存核对结果" : "只保存核对次数") {
                    if let count = Int(enteredCount) { save(count) }
                }.disabled(Int(enteredCount).map { !(0...999).contains($0) } ?? true)
                if clip.confirmedRepetitions != nil {
                    Button("清除核对次数", role: .destructive) { save(nil) }
                }
                if let issue { Text(issue).foregroundStyle(Ink.warning) }
            }.navigationTitle("核对录像次数")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
        }
    }

    private func save(_ count: Int?) {
        guard let item = store.videoReportItem(for: clip.id),
              draftSet.map({ store.draftVideoSet(for: item) == $0 }) ??
                item.canSaveVerification(from: clip, prefilled: initialSuggestion) else {
            issue = "录像已有变化，请返回后重新核对。"
            return
        }
        if store.confirmRepetitions(count, for: clip.id) { dismiss() }
        else { issue = store.storageError ?? "核对结果没能保存，请重试。" }
    }
}

struct ClipEndPicker: View {
    let url: URL
    let duration: Double
    @Binding var window: ClipWindow
    @Environment(\.dismiss) private var dismiss
    @State private var draft: ClipWindow
    @State private var still: CGImage?
    @State private var failed = false

    init(url: URL, duration: Double, window: Binding<ClipWindow>) {
        self.url = url
        self.duration = duration
        _window = window
        _draft = State(initialValue: window.wrappedValue)
    }

    private var end: Double { draft.end ?? duration }
    private var last: Double { draft.lastTick(duration: duration) }
    private var first: Double { draft.start + ClipWindow.minimum }
    private var tick: Double { draft.end ?? last }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("停在最后一次回位之后，给动作留出一点余量。").font(.subheadline)
                ZStack {
                    Color.black
                    if let still {
                        Image(decorative: still, scale: 1).resizable().scaledToFit()
                            .accessibilityElement().accessibilityLabel("终点前的录像画面")
                            .accessibilityIdentifier("clip.endPreview")
                    } else if failed {
                        Text("无法预览，请换一个时间点。").foregroundStyle(.white)
                    } else { ProgressView().tint(.white) }
                }
                .frame(height: 300).clipShape(RoundedRectangle(cornerRadius: 14))
                Text(String(format: "终点 %d:%05.2f", Int(end) / 60, end.truncatingRemainder(dividingBy: 60)))
                    .font(.title3.bold().monospacedDigit())
                if last > first {
                    HStack {
                        Button { draft.setEnd(tick - 0.25, duration: duration) } label: {
                            Image(systemName: "chevron.backward").frame(width: 44, height: 44)
                        }.disabled(tick <= first).accessibilityLabel("终点提前一格")
                        Slider(value: Binding(get: { tick }, set: { draft.setEnd($0, duration: duration) }),
                               in: first...last, step: 0.25)
                            .accessibilityLabel("分析终点")
                            .accessibilityValue(end.formatted() + " 秒")
                        Button { draft.setEnd(tick + 0.25, duration: duration) } label: {
                            Image(systemName: "chevron.forward").frame(width: 44, height: 44)
                        }.disabled(tick >= last).accessibilityLabel("终点延后一格")
                    }
                }
                Text(String(format: "选中 %.2f 秒 · 跳过片尾 %.2f 秒", end - draft.start, duration - end))
                    .font(.subheadline.monospacedDigit())
                Button("恢复到片尾") { draft.end = nil }.disabled(draft.end == nil)
                Text("只调整分析范围，原片和已选中的训练者保持不变。").font(.footnote).foregroundStyle(.secondary)
            }.padding()
        }
        .navigationTitle("调整终点").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("确定") { window.end = draft.end; dismiss() }
            }
        }
        .task(id: end) {
            let cutoff = end
            still = nil
            failed = false
            do {
                try await Task.sleep(for: .milliseconds(130))
                let image = try await ClipPreviewReader.endImage(url: url, cutoff: cutoff)
                try Task.checkCancellation()
                if end == cutoff { still = image }
            } catch {
                if !Task.isCancelled, end == cutoff { failed = true }
            }
        }
    }
}

struct TrainingPersonPicker: View {
    let frame: PoseFrame
    let selected: Int?
    let choose: (Int) -> Void

    var body: some View {
        let association = frame.association
        let order = association.previewOrder
        Image(decorative: frame.image, scale: 1)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    ForEach(order.indices, id: \.self) { position in
                        let index = order[position]
                        let box = frame.people[index].box
                        let enabled = association.isDistinct(index)
                        let chosen = selected == index
                        Button { choose(index) } label: {
                            Text("\(position + 1)")
                                .font(.headline.monospacedDigit())
                                .foregroundStyle(chosen ? Color.black : Color.white)
                                .padding(5)
                                .background(chosen ? Ink.accent : Color.black.opacity(0.8), in: Circle())
                                .frame(width: max(44, box.width * proxy.size.width),
                                       height: max(44, box.height * proxy.size.height))
                                .overlay {
                                    Rectangle().strokeBorder(chosen ? Ink.accent : (enabled ? Color.white : Ink.warning),
                                                             lineWidth: chosen ? 3 : 1)
                                }
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!enabled)
                        .position(x: box.midX * proxy.size.width, y: (1 - box.midY) * proxy.size.height)
                        .accessibilityLabel("训练者 \(position + 1) 号")
                        .accessibilityValue(enabled ? (chosen ? "已选中" : "未选中") : "与旁人重叠，换帧后再选")
                        .accessibilityIdentifier("pose.person.\(position + 1)")
                    }
                }
            }
        if order.contains(where: { !association.isDistinct($0) }) {
            Label("黄框内的人物重叠，暂时无法选择。请调到你和旁人分开的画面。", systemImage: "person.2")
                .font(.footnote).foregroundStyle(Ink.warning)
        }
        if let selected, let number = order.firstIndex(of: selected) {
            Label("已选 \(number + 1) 号 · 再点一次可取消", systemImage: "checkmark.circle.fill")
                .font(.subheadline).foregroundStyle(Ink.accent)
        } else if order.count > 1 && order.contains(where: { association.isDistinct($0) }) {
            Text("画面中有 \(order.count) 人，编号从左到右排列。")
                .font(.footnote).foregroundStyle(Ink.muted)
        }
    }
}

struct VideoSetRequest: Identifiable {
    let context: FitnessStore.VideoSetContext
    let count: Int
    var id: UUID { context.clipID }
    var title: String {
        if count == 0 { return "保留原组，解除录像关联" }
        return context.linked == nil ? "把这 \(count) 次记到训练" : "把原来那组改为 \(count) 次"
    }
}

struct VideoSetEditor: View {
    @EnvironmentObject private var store: FitnessStore
    @Environment(\.dismiss) private var dismiss
    let context: FitnessStore.VideoSetContext
    let count: Int

    private enum Target: Hashable {
        case newSet, existing(UUID)
    }
    @State private var target: Target?
    @State private var weight = ""
    @State private var issue: String?

    init(context: FitnessStore.VideoSetContext, count: Int) {
        self.context = context
        self.count = count
        let initial: Target? = context.linked.map { Target.existing($0.id) }
            ?? (context.hasReplacementChoice ? nil : Target.newSet)
        _target = State(initialValue: initial)
    }

    var body: some View {
        Form {
            Section(context.exercise) {
                Text("本人核对 · \(count) 次")
                if let linked = context.linked {
                    Text("已关联的一组 · " + recordLabel(linked))
                } else if context.hasReplacementChoice {
                    Picker("计入哪一组", selection: $target) {
                        Text("请选择").tag(nil as Target?)
                        Text("新增一组").tag(Target.newSet as Target?)
                        ForEach(Array(context.records.enumerated()), id: \.element.id) { index, record in
                            if context.canReplace(record) {
                                let action = record.videoClipID == nil ? "更新" : "原片已移除，重新关联"
                                Text("\(action)第 \(index + 1) 组 · " + recordLabel(record))
                                    .tag(Target.existing(record.id) as Target?)
                            }
                        }
                    }.accessibilityIdentifier("videoSet.target")
                }
                if count == 0 {
                    Text("这组的次数和重量都会保留，录像也还在。以后这段录像和这组记录可以分别修改。")
                        .font(.footnote)
                } else if target == .newSet {
                    TextField("本组重量（kg，选填）", text: $weight).keyboardType(.decimalPad)
                        .accessibilityIdentifier("videoSet.weight")
                } else if case .existing(let id) = target {
                    let relinking = context.linked == nil && context.records.first(where: { $0.id == id })?.videoClipID != nil
                    Text(relinking ? "将这段录像关联到原来那组，更新次数，保留原来的重量和组数。"
                         : "使用本段录像核对的次数，沿用这组原来的负重。").font(.footnote)
                }
            }
            if let issue { Text(issue).foregroundStyle(Ink.warning) }
        }
        .navigationTitle(count == 0 ? "解除录像关联" : "计入本次训练")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button(count == 0 ? "解除关联" : "保存到训练", action: save)
                    .accessibilityIdentifier("videoSet.save")
                    .disabled(target == nil || (target == .newSet && MeasurementInput.invalid(weight, range: 0...1000)))
            }
        }
    }

    private func save() {
        guard let target else { return }
        let previous: SetRecord?
        if case .existing(let id) = target {
            guard let match = context.records.first(where: { $0.id == id }) else { return }
            previous = match
        } else {
            previous = nil
        }
        let saved = count == 0
            ? store.unlinkZeroCountSet(in: context)
            : store.saveVideoSet(for: context.clipID, count: count, replacing: previous,
                                 kilograms: target == .newSet ? MeasurementInput.value(weight) : nil,
                                 expecting: context)
        if saved {
            dismiss()
        } else {
            issue = store.storageError ?? "这次训练或录像核对结果已更新，请返回后重新选择。"
        }
    }
}
