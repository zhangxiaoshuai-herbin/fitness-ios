import AVFoundation
import SwiftUI

struct ClipAnalysisView: View {
    @EnvironmentObject private var store: FitnessStore
    let clip: TrainingClip
    @State private var duration = 0.0
    @State private var window = ClipWindow()
    @State private var editingEnd = false
    private var timestamp: Double { window.start }
    @State private var seedTime = 0.0
    @State private var seed: PoseFrame?
    @State private var selection: Int?
    private var analyzing: Bool { store.analyzingClip == clip.id }
    private var queuePosition: Int? { store.queuedAnalysisPosition(for: clip.id) }
    @State private var message: String?
    @State private var reselecting = false
    @State private var editingCount = false
    @State private var pendingSet: VideoSetRequest?
    @State private var enteredCount = ""
    private var confirmed: Int? { store.clips.first { $0.id == clip.id }?.confirmedRepetitions }
    private var failure: ClipAnalysisFailure? { store.clips.first { $0.id == clip.id }?.analysisFailure }
    private var choosing: Bool {
        clip.canAnalyze && (reselecting || failure == .choosePerson || (review == nil && failure?.retrySelection == nil))
    }
    private var review: MotionReview? { store.clips.first { $0.id == clip.id }?.review }
    var body: some View {
        Screen {
            if let review {
                Panel {
                    if analyzing || queuePosition != nil || failure != nil {
                        Text("上次完成的分析").font(.footnote).foregroundStyle(Ink.muted)
                    }
                    Text(review.headline).font(.title2.bold())
                    Text("片段 \(stamp(review.start))–\(stamp(review.end)) · 关节可见 \(review.visibleSamples)/\(review.samples) 帧")
                        .font(.footnote).foregroundStyle(Ink.muted)
                    Text(review.stopReason?.guidance ?? (review.interrupted ? "跟踪到最后一次确认的位置。可回看中断处核对次数。" : "已分析至片段结尾。可回看录像核对次数。"))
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
                    } else if review.needsCoverageReview && review.unconfirmedBendTime == nil {
                        Text("部分画面中关节位置不清，自动次数只覆盖能确认的往返。可回看整组并保存自己核对的次数。")
                            .font(.footnote).foregroundStyle(Ink.warning)
                    }
                    if let seconds = review.processingSeconds {
                        Text("本机分析用时 " + seconds.formatted(.number.precision(.fractionLength(1))) + " 秒")
                            .font(.footnote).foregroundStyle(Ink.muted)
                    }
                    if let station = GymStation(rawValue: clip.station), !review.bendHighlights.isEmpty,
                       confirmed == nil || confirmed == review.completions.count {
                        BendReviewLink(station: station, review: review, url: store.clipURL(clip))
                    }
                    if let station = GymStation(rawValue: clip.station),
                       let tempo = review.comparableTempo(confirmed: confirmed) {
                        RepTempoLink(tempo: tempo, station: station, url: store.clipURL(clip),
                                     isExcerpt: review.startsMidClip || review.requestedEnd != nil)
                    } else if let confirmed, confirmed != review.completions.count, !review.completions.isEmpty {
                        Text("核对次数与自动计数不同。以下时间点只对应自动识别的动作。")
                            .font(.footnote).foregroundStyle(Ink.muted)
                    }
                    if !review.hasUsableCoverage {
                        if let station = GymStation(rawValue: clip.station) {
                            Text(station.guide)
                                .font(.subheadline)
                        }
                    }
                    if review.hasUsableCoverage && !review.completions.isEmpty &&
                        review.comparableTempo(confirmed: confirmed) == nil {
                        DisclosureGroup("逐次回看 · \(review.completions.count) 次") {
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
                    NavigationLink(review.reviewLink.label) {
                        ClipPlayer(url: store.clipURL(clip), startTime: review.reviewLink.time)
                    }
                }
            }
            if let warning = store.analysisFailures[clip.id] ?? failure?.message {
                Text(warning).foregroundStyle(Ink.warning)
            }
            Panel {
                if let confirmed { Text("本人核对 · \(confirmed) 次").font(.headline) }
                NavigationLink("回看整段录像") { ClipPlayer(url: store.clipURL(clip), startTime: 0) }
                Button(confirmed == nil ? "手动核对本段次数" : "修改核对次数") {
                    if let confirmed {
                        enteredCount = String(confirmed)
                    } else if let review, !review.needsCountCheck {
                        enteredCount = String(review.completions.count)
                    } else {
                        enteredCount = ""
                    }
                    editingCount = true
                }
                if let confirmed, let context = store.videoSetContext(for: clip.id) {
                    if let linked = context.linked, linked.reps == confirmed {
                        Label("已计入本次训练 · \(linked.reps) 次", systemImage: "checkmark.circle")
                            .font(.footnote).foregroundStyle(Ink.muted)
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
            } else if failure?.retrySelection != nil && !reselecting {
                Button("从上次选定的画面重试") { store.retryAnalysis(for: clip.id) }
                    .buttonStyle(ActionButton())
                Button("重选范围和训练者") { selectAgain() }.buttonStyle(ActionButton(prominent: false))
            } else if choosing {
                Text("把起点调到准备姿势，点选自己的编号。最后一次回位后还有休息画面，可以调整终点。")
                    .font(.subheadline)
                if duration > 0.4 {
                    let last = window.lastStart(duration: duration)
                    if last > 0 {
                        HStack {
                            Button { window.start = max(0, timestamp - 0.25) } label: {
                                Image(systemName: "chevron.backward").frame(width: 44, height: 44)
                            }.accessibilityLabel("往前 0.25 秒").disabled(timestamp <= 0)
                            Slider(value: $window.start, in: 0...last, step: 0.25)
                                .accessibilityLabel("分析起点")
                                .accessibilityValue(stamp(timestamp))
                            Button { window.start = min(last, timestamp + 0.25) } label: {
                                Image(systemName: "chevron.forward").frame(width: 44, height: 44)
                            }.accessibilityLabel("往后 0.25 秒").disabled(timestamp >= last)
                        }
                    }
                    if duration > ClipWindow.minimum {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(stamp(timestamp)) – \(stamp(window.end ?? duration))")
                                    .font(.subheadline.monospacedDigit())
                                    .accessibilityIdentifier("clip.range")
                                Text("分析 " + secondsLabel((window.end ?? duration) - timestamp) + " · 保留原片")
                                    .font(.footnote).foregroundStyle(Ink.muted)
                            }
                            Spacer()
                            Button("调整终点") { editingEnd = true }
                                .frame(minHeight: 44).accessibilityIdentifier("clip.editEnd")
                        }
                    }
                }
                if let seed, seedTime == timestamp {
                    TrainingPersonPicker(frame: seed, selected: selection) { index in
                        selection = index
                        message = nil
                    }
                    if clip.station == GymStation.bench.rawValue, selection != nil {
                        Text("卧推按所选人的肩、肘和手腕计数。建议从起杠后手臂伸直的位置开始。")
                            .font(.footnote).foregroundStyle(Ink.muted)
                    }
                    if clip.station == GymStation.cable.rawValue, selection != nil {
                        Text("建议从拉杆在高位、手臂伸展的画面开始。一次完整下拉并回到高位记为一次。")
                            .font(.footnote).foregroundStyle(Ink.muted)
                    }
                    if clip.station == GymStation.pushup.rawValue, selection != nil {
                        Text("从侧面拍到完整身体，在手臂伸展的准备画面点选自己。一次可见的下放和撑回记为一次。")
                            .font(.footnote).foregroundStyle(Ink.muted)
                    }
                    if seed.people.isEmpty { Text("这帧没有清晰的训练者。拖动时间条换一帧。").foregroundStyle(Ink.muted) }
                } else if message == nil { ProgressView("读取录像画面") }
                if let message { Text(message).foregroundStyle(Ink.warning) }
                if let seed, seedTime == timestamp, let selection {
                    Button(store.analyzingClip == nil
                           ? (review == nil ? "分析选中的训练者" : "重新分析并替换结果")
                           : "加入分析队列") {
                        analyze(seed, selection)
                    }.buttonStyle(ActionButton())
                }
            } else if clip.canAnalyze {
                Button("重选范围和训练者") { selectAgain() }.buttonStyle(ActionButton(prominent: false))
            }
        }.navigationTitle(clip.canAnalyze ? "训练录像分析" : "训练录像")
        .sheet(isPresented: $editingEnd) {
            NavigationStack {
                ClipEndPicker(url: store.clipURL(clip), duration: duration, window: $window)
            }
        }
        .sheet(isPresented: $editingCount) {
            NavigationStack {
                Form {
                    TextField("实际完成次数", text: $enteredCount).keyboardType(.numberPad)
                    Text("核对结果先保存在录像里，按需计入这次训练。").font(.footnote)
                    Button("保存核对结果") {
                        if let count = Int(enteredCount), store.confirmRepetitions(count, for: clip.id) { editingCount = false }
                    }.disabled(Int(enteredCount).map { !(0...999).contains($0) } ?? true)
                    if confirmed != nil {
                        Button("清除核对次数", role: .destructive) {
                            if store.confirmRepetitions(nil, for: clip.id) { editingCount = false }
                        }
                    }
                }.navigationTitle("核对录像次数")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { editingCount = false } } }
            }
        }
        .sheet(item: $pendingSet) { request in
            NavigationStack { VideoSetEditor(context: request.context, count: request.count) }
        }
        .task(id: choosing && !analyzing && queuePosition == nil ? timestamp : nil) {
            guard choosing && !analyzing && queuePosition == nil else { return }
            let requested = timestamp
            selection = nil; seed = nil; message = nil
            do {
                // Coalesce slider changes without leaving the previous selection actionable.
                if duration > 0 { try await Task.sleep(for: .milliseconds(140)) }
                let asset = AVURLAsset(url: store.clipURL(clip))
                let length = try await asset.load(.duration).seconds
                guard length.isFinite, length > 0.25 else { throw CocoaError(.fileReadCorruptFile) }
                try Task.checkCancellation()
                duration = length
                let frame = try await ClipPoseReader(asset: asset, station: clip.station).frame(requested)
                try Task.checkCancellation()
                guard requested == timestamp else { return }
                seedTime = requested
                seed = frame
            } catch {
                if !Task.isCancelled { message = "无法读取这一帧，请换一个时间点或检查本机录像。" }
            }
        }
    }

    private func stamp(_ t: Double) -> String { String(format: "%d:%05.2f", Int(t)/60, t.truncatingRemainder(dividingBy: 60)) }
    private func secondsLabel(_ t: Double) -> String { t.formatted(.number.precision(.fractionLength(1))) + " 秒" }

    private func selectAgain() {
        window = failure?.retrySelection?.window
            ?? ClipWindow(start: review?.requestedStart ?? 0, end: review?.requestedEnd)
        seed = nil
        selection = nil
        reselecting = true
    }

    private func analyze(_ frame: PoseFrame, _ index: Int) {
        let reader = ClipPoseReader(asset: AVURLAsset(url: store.clipURL(clip)), station: clip.station)
        guard seedTime == timestamp, frame.association.isDistinct(index) else {
            message = "你和旁人的身体轮廓重叠了。请换到两人分开的画面，再点选自己。"
            return
        }
        guard reader.usesBench || reader.angle(frame.people[index], side: .left, image: frame.image) != nil ||
              reader.angle(frame.people[index], side: .right, image: frame.image) != nil else {
            message = "当前侧面的动作关节不清晰，请换一帧。"; return
        }
        let target = ClipAnalysisSelection(requestedTime: seedTime, frameTime: frame.time,
                                           torso: frame.people[index].torso, requestedEnd: window.end)
        guard store.enqueueAnalysis(for: clip.id, selection: target) else { return }
        message = nil
        reselecting = false
        seed = nil
        selection = nil
    }
}

private struct ClipEndPicker: View {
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
                let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
                generator.appliesPreferredTrackTransform = true
                generator.maximumSize = CGSize(width: 720, height: 720)
                generator.requestedTimeToleranceBefore = CMTime(seconds: 0.15, preferredTimescale: 600)
                generator.requestedTimeToleranceAfter = .zero
                let sample = try await generator.image(at: CMTime(seconds: cutoff - 0.01, preferredTimescale: 600))
                try Task.checkCancellation()
                if end == cutoff { still = sample.image }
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
            Label("已选 \(number + 1) 号 · 只跟踪绿框内的人", systemImage: "checkmark.circle.fill")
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
            ?? (context.records.allSatisfy { $0.videoClipID != nil } ? Target.newSet : nil)
        _target = State(initialValue: initial)
    }

    var body: some View {
        Form {
            Section(context.exercise) {
                Text("本人核对 · \(count) 次")
                if let linked = context.linked {
                    Text("已关联的一组 · " + recordLabel(linked))
                } else if context.records.contains(where: { $0.videoClipID == nil }) {
                    Picker("计入哪一组", selection: $target) {
                        Text("请选择").tag(nil as Target?)
                        Text("新增一组").tag(Target.newSet as Target?)
                        ForEach(Array(context.records.enumerated()), id: \.element.id) { index, record in
                            if record.videoClipID == nil {
                                Text("更新第 \(index + 1) 组 · " + recordLabel(record))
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
                } else if target != nil {
                    Text("使用本段录像核对的次数，沿用这组原来的负重。").font(.footnote)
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
