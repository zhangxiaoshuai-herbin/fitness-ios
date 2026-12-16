import AVFoundation
import SwiftUI

/// One worker per queued run. Decoder creation, including the first open of a
/// local movie, stays off the main actor. The store alone commits the result.
actor ClipAnalysisWorker {
    func analyze(url: URL, station: String, selection: ClipAnalysisSelection, activity: AnalysisActivity,
                 progress: @escaping @Sendable (Double) async -> Void) async throws -> MotionReview {
        try Task.checkCancellation()
        let started = await activity.activeTime
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        try Task.checkCancellation()
        if let boundary = selection.resumeAfter {
            guard selection.requestedTime > boundary, selection.frameTime > boundary,
                  let limit = selection.window.limit(duration: duration, frameTime: selection.frameTime),
                  selection.requestedTime <= selection.window.lastStart(duration: duration),
                  limit - selection.frameTime >= 1 else { throw ClipSelectionLost() }
        }
        var reader = ClipPoseReader(asset: asset, station: station)
        reader.activity = activity
        var review = try await reader.analyze(selection: selection, duration: duration, progress: progress)
        try Task.checkCancellation()
        // Include movie startup and subject revalidation, excluding time waiting
        // for a turn in the queue or suspended in the background.
        let finished = await activity.activeTime
        review.processingSeconds = max(0, finished - started)
        return review
    }
}

struct ClipSelectionDraft: Identifiable {
    let id = UUID()
    let window: ClipWindow
    let earlier: MotionReview?

    init(window: ClipWindow = ClipWindow()) {
        self.window = window
        earlier = nil
    }

    init(continuing review: MotionReview) {
        earlier = review
        window = ClipWindow(start: review.nextTrackingStart, end: review.requestedEnd)
    }

    var first: Double { earlier?.nextTrackingStart ?? 0 }

    func canOpen(duration: Double) -> Bool {
        guard duration.isFinite, duration > 0.25 else { return false }
        guard let earlier else { return true }
        let limit = window.end ?? duration
        return earlier.canResumeTracking && limit <= duration && limit - first >= ClipWindow.minimum
    }
}

struct ClipSelectionPanel: View {
    @EnvironmentObject private var store: FitnessStore
    let clip: TrainingClip
    let draft: ClipSelectionDraft
    let onQueued: () -> Void

    private struct Request: Equatable {
        let clipID: UUID
        let time: Double
        let attempt: Int
    }

    private struct Search: Equatable {
        let request: Request
        let last: Double
    }
    @State private var search: Search?
    @State private var duration = 0.0
    @State private var window: ClipWindow
    @State private var editingEnd = false
    @State private var retry = 0
    @State private var current: Request?
    @State private var still: PoseFrame?
    @State private var seed: PoseFrame?
    @State private var usable = Set<Int>()
    @State private var selection: Int?
    @State private var warning: String?
    @State private var sideConfirmed = false

    init(clip: TrainingClip, draft: ClipSelectionDraft, onQueued: @escaping () -> Void) {
        self.clip = clip
        self.draft = draft
        self.onQueued = onQueued
        _window = State(initialValue: draft.window)
    }

    private var request: Request { Request(clipID: clip.id, time: window.start, attempt: retry) }
    private var last: Double { window.lastStart(duration: duration) }
    private var resuming: Bool { draft.earlier != nil }
    private var tooShort: Bool { duration > 0 && !draft.canOpen(duration: duration) }

    var body: some View {
        if clip.isLegPress && !sideConfirmed {
            LegPressSideGuide(url: store.clipURL(clip)) { sideConfirmed = true }
        } else {
            selector
        }
    }

    @ViewBuilder private var selector: some View {
        let pending = request
        VStack(alignment: .leading, spacing: 14) {
            if let earlier = draft.earlier {
                Label("保留中断前的 \(earlier.completions.count) 次", systemImage: "checkmark.circle")
                    .font(.headline).foregroundStyle(Ink.accent)
                    .accessibilityIdentifier("clip.keepCount")
                if tooShort {
                    Text("片尾剩下的时间太短，无法继续跟踪。请返回录像，回看后手动核对整组次数。")
                        .foregroundStyle(Ink.warning)
                        .accessibilityIdentifier("clip.insufficientTail")
                } else {
                    Text("往后找到你和旁人分开的画面，在下一次动作开始前重新点选自己。")
                        .font(.subheadline)
                    Text("从 \(stamp(earlier.end)) 到新起点之间不计次。原来的手动记录会保留。")
                        .font(.footnote).foregroundStyle(Ink.muted)
                }
            } else {
                Text("把起点调到准备姿势，点选自己的编号。最后一次回位后还有休息画面，可以调整终点。")
                    .font(.subheadline)
            }
            if !tooShort {
                if duration > 0.4 { controls }
                if current == pending, let seed {
                    if usable.isEmpty && last > window.start {
                        HStack {
                            if search != nil { ProgressView() }
                            Button(search == nil ? "向后找清晰画面" : "停止查找") {
                                warning = nil
                                selection = nil
                                search = search == nil ? Search(request: pending, last: last) : nil
                            }.frame(minHeight: 44).accessibilityIdentifier("clip.findFrame")
                        }
                    }
                    picker(seed)
                } else {
                    if current == pending, let still {
                        Image(decorative: still.image, scale: 1)
                            .resizable().scaledToFit()
                            .accessibilityElement().accessibilityLabel("选定起点的录像画面")
                            .accessibilityIdentifier("clip.startPreview")
                    }
                    if current != pending || warning == nil {
                        ProgressView(current == pending && still != nil ? "正在找画面中的人" : "读取录像画面")
                    }
                }
                if current == pending, let warning {
                    Text(warning).font(.subheadline).foregroundStyle(Ink.warning)
                    if seed == nil {
                        Button("重试这一帧") { retry += 1 }.frame(minHeight: 44)
                            .accessibilityIdentifier("clip.retryFrame")
                    }
                }
            }
        }
        .task(id: pending) { await load(pending) }
        .onChange(of: pending) { _, _ in search = nil }
        .onChange(of: window.end) { _, _ in search = nil }
        .onChange(of: editingEnd) { _, editing in if editing { search = nil } }
        .task(id: search) {
            guard let search else { return }
            await seek(search)
        }
        .sheet(isPresented: $editingEnd) {
            NavigationStack { ClipEndPicker(url: store.clipURL(clip), duration: duration, window: $window) }
        }
    }

    @ViewBuilder private var controls: some View {
        if last > draft.first {
            HStack {
                Button { window.start = max(draft.first, window.start - 0.25) } label: {
                    Image(systemName: "chevron.backward").frame(width: 44, height: 44)
                }.accessibilityLabel("往前 0.25 秒").disabled(window.start <= draft.first)
                    .accessibilityIdentifier("clip.earlier")
                Slider(value: $window.start, in: draft.first...last, step: 0.25)
                    .accessibilityLabel("分析起点").accessibilityValue(stamp(window.start))
                Button { window.start = min(last, window.start + 0.25) } label: {
                    Image(systemName: "chevron.forward").frame(width: 44, height: 44)
                }.accessibilityLabel("往后 0.25 秒").disabled(window.start >= last)
                    .accessibilityIdentifier("clip.later")
            }
        }
        if duration >= ClipWindow.minimum {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(stamp(window.start)) – \(stamp(window.end ?? duration))")
                        .font(.subheadline.monospacedDigit()).accessibilityIdentifier("clip.range")
                    let span = ((window.end ?? duration) - window.start).formatted(.number.precision(.fractionLength(1)))
                    Text(resuming ? "从这里接着看 \(span) 秒" : "分析 \(span) 秒 · 保留原片")
                        .font(.footnote).foregroundStyle(Ink.muted)
                }
                if !resuming {
                    Spacer()
                    Button("调整终点") { editingEnd = true }
                        .frame(minHeight: 44).accessibilityIdentifier("clip.editEnd")
                }
            }
        }
    }

    @ViewBuilder
    private func picker(_ frame: PoseFrame) -> some View {
        TrainingPersonPicker(frame: frame, selected: selection) { index in
            search = nil
            selection = index
            warning = nil
        }
        if frame.people.isEmpty {
            Text("这帧没有清晰的训练者。拖动时间条换一帧。").foregroundStyle(Ink.muted)
        }
        if let selection {
            switch GymStation(rawValue: clip.station) {
            case .bench:
                Text("卧推按所选人的肩、肘和手腕计数。建议从起杠后手臂伸直的位置开始。")
                    .font(.footnote).foregroundStyle(Ink.muted)
            case .cable:
                Text("建议从拉杆在高位、手臂伸展的画面开始。一次完整下拉并回到高位记为一次。")
                    .font(.footnote).foregroundStyle(Ink.muted)
            case .legPress:
                Text("从第一次收腿前、踏板还在高处的画面开始。收回再推回算一次，记组前请回看核对。")
                    .font(.footnote).foregroundStyle(Ink.muted)
            case .pushup:
                Text("从侧面拍到完整身体，在手臂伸展的准备画面点选自己。一次可见的下放和撑回记为一次。")
                    .font(.footnote).foregroundStyle(Ink.muted)
            default: EmptyView()
            }
            if usable.contains(selection) {
                Button(startTitle) { enqueue(frame, index: selection) }
                    .buttonStyle(ActionButton()).accessibilityIdentifier("clip.analyzeSelected")
            } else if clip.isLegPress {
                Text("这帧看不清准备姿势。找一帧靠背在左、踏板在右上方，肩膀到脚踝都露出来的画面。")
                    .foregroundStyle(Ink.warning)
            } else {
                Text("看不清动作关节。请换到身体和关节都清楚的画面。").foregroundStyle(Ink.warning)
            }
        }
    }

    private var startTitle: String {
        if resuming { return store.analyzingClip == nil ? "接着分析" : "排队接着分析" }
        if clip.review != nil { return "重新分析并替换结果" }
        return store.analyzingClip == nil ? "分析选中的训练者" : "加入分析队列"
    }

    private func stamp(_ t: Double) -> String { String(format: "%d:%05.2f", Int(t)/60, t.truncatingRemainder(dividingBy: 60)) }

    @MainActor
    private func seek(_ target: Search) async {
        let reader = ClipPreviewReader(url: store.clipURL(clip), station: clip.station)
        do {
            let found = try await reader.nextStart(after: target.request.time, through: target.last)
            guard !Task.isCancelled, search == target, request == target.request, last == target.last else { return }
            search = nil
            if let found {
                window.start = found.requestedTime
            } else {
                warning = "附近没找到清晰的训练者。拖动时间条，换到准备动作附近再试。"
            }
        } catch {
            guard !Task.isCancelled, search == target, request == target.request else { return }
            search = nil
            warning = "暂时找不到合适的画面。可以拖动时间条自己选。"
        }
    }

    @MainActor
    private func load(_ pending: Request) async {
        guard !Task.isCancelled, pending == request else { return }
        current = pending
        selection = nil
        seed = nil
        still = nil
        usable = []
        warning = nil
        let reader = ClipPreviewReader(url: store.clipURL(clip), station: clip.station)
        do {
            if duration > 0 { try await Task.sleep(for: .milliseconds(140)) }
            let length = try await reader.duration()
            guard !Task.isCancelled, pending == request else { return }
            duration = length
            guard draft.canOpen(duration: length) else { return }
            // Older stored selections can be closer to the end than modern sliders allow.
            if window.end.map({ $0 > length }) == true { window.end = nil }
            if window.start > last { window.start = last; return }
            let image = try await reader.decode(at: pending.time)
            guard !Task.isCancelled, pending == request else { return }
            still = image
            let frame = try await reader.identify(image)
            var valid = Set<Int>()
            for index in frame.people.indices {
                try Task.checkCancellation()
                if await reader.canStart(frame, index: index) { valid.insert(index) }
            }
            guard !Task.isCancelled, pending == request else { return }
            usable = valid
            seed = frame
            still = nil
        } catch {
            guard !Task.isCancelled, pending == request else { return }
            if still != nil {
                warning = "画面已读到，暂时无法识别人物。可以换一帧，或回看整段手动核对。"
            } else if duration == 0 {
                warning = "无法读取这段录像的时长，请检查原片是否完整。"
            } else {
                warning = "无法读取这一帧，请换一个时间点。"
            }
        }
    }

    private func enqueue(_ frame: PoseFrame, index: Int) {
        guard current == request, usable.contains(index), frame.people.indices.contains(index),
              frame.association.isDistinct(index) else { return }
        let selection = ClipAnalysisSelection(requestedTime: window.start, frameTime: frame.time,
            torso: frame.people[index].torso, requestedEnd: window.end, resumeAfter: draft.earlier?.end)
        guard let latest = store.clips.first(where: { $0.id == clip.id }),
              latest.review == clip.review, latest.pendingAnalysis == nil, latest.analysisFailure == clip.analysisFailure,
              draft.earlier == nil || draft.earlier == latest.review,
              store.enqueueAnalysis(for: clip.id, selection: selection) else {
            warning = "录像状态有变化，请返回录像再选一次。"
            return
        }
        onQueued()
    }
}
