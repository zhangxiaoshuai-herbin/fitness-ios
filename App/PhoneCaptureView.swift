import AVKit
import SwiftUI

@MainActor
struct PhoneCaptureView: View {
    @EnvironmentObject private var store: FitnessStore
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @StateObject private var camera = PhoneCamera()
    @Environment(\.capturePhoto) private var standalonePhoto
    @StateObject private var voice = HeadphoneCoach()
    private let plan: CapturePlan
    @State private var exercise: ImportedExercise
    // Bodyweight squats use the full-body corners, without the rack edge detector.
    @State private var bodyOnly = false
    private var scanning: Bool { plan.scansForEquipment(exercise) && !bodyOnly }
    private var preset: GymStation? { exercise == .airSquat ? nil : exercise.cameraStation }
    private var station: GymStation? { scanning ? camera.automaticGuide : preset }
    // A provisional overlay never becomes the station used by record().
    private var previewHint: EquipmentHint? {
        guard scanning, station == nil, camera.level, camera.state == .ready,
              !camera.fullBody.confirmed else { return nil }
        return camera.previewHint
    }
    private var aligned: Bool {
        PhoneFraming.ready(station: station, level: camera.level, outlineReady: camera.outlineReady, confirmed: true)
    }
    @State private var nextSet: PhoneCamera.Reference?
    @State private var receipt: CaptureReceipt?
    @State private var recordingPhotoID: UUID?
    @State private var requestedPhotoID: UUID?

    private var canRequestAnalysis: Bool {
        recordingPhotoID != nil && recordingPhotoID == trainingPhoto?.id && phase == .active
    }
    private let done: () -> Void
    private let initialWorkoutID: UUID?
    private var workoutID: UUID? { initialWorkoutID ?? store.data.workoutDraft?.id }

    init(workoutID: UUID?, plan: CapturePlan, done: @escaping () -> Void) {
        self.done = done
        initialWorkoutID = workoutID
        self.plan = plan
        _exercise = State(initialValue: plan.suggestion)
    }

    private var busy: Bool { camera.state == .recording || camera.state == .saving }
    private var trainingPhoto: TrainingPhotoLock? {
        let photo = workoutID == nil ? standalonePhoto : store.trainingLock
        return photo?.workoutID == workoutID ? photo : nil
    }

    private var previousIssue: SideViewCue.Issue? {
        guard voice.enabled, let workoutID, let photo = trainingPhoto, let station = exercise.cameraStation,
              let clip = store.clips.filter({
                  $0.workoutID == workoutID && $0.station == station.rawValue && $0.date >= photo.created
              }).max(by: { $0.date < $1.date }),
              let item = store.videoReportItem(for: clip.id), let review = item.currentReview,
              clip.confirmedRepetitions == review.completions.count, RepCoaching(item: item) != nil else { return nil }
        return review.sideViewCue?.issue
    }

    var body: some View {
        content
            .onDisappear {
                if receipt?.reviewing != true { nextSet = nil }
                voice.disable()
                camera.muteCoach()
            }
            .onChange(of: phase) { _, next in
                if next != .active { nextSet = nil; voice.disable(); recordingPhotoID = nil; requestedPhotoID = nil }
            }
            .onChange(of: workoutID) { _, _ in nextSet = nil; camera.select(preset, scan: scanning) }
            .onChange(of: trainingPhoto?.id) { _, _ in voice.disable() }
            .onChange(of: voice.recordingID) { old, new in
                if old != nil && new == nil { camera.muteCoach() }
            }
            .onChange(of: camera.state) { old, new in
                if old == .recording && new == .saving { voice.finish() }
            }
    }

    @ViewBuilder private var content: some View {
        if let receipt, receipt.reviewing, let clip = receipt.recording(in: store.clips) {
            SavedCaptureView(clip: clip, next: { self.receipt?.continueCapturing() }, done: done,
                             preview: receipt.preview, directPhotoID: receipt.directPhotoID)
                .id(clip.id)
        } else {
            capture
        }
    }

    private var capture: some View {
        Screen {
            #if DEBUG && targetEnvironment(simulator)
            if let movie = CaptureReceipt.testMovie {
                Button("用当前动作保存样片") {
                    guard let file = reserve() else { return }
                    let saveOnly = ProcessInfo.processInfo.environment["FITNESS_UI_TEST_SAVE_ONLY"] == "1"
                    requestedPhotoID = canRequestAnalysis && !saveOnly ? recordingPhotoID : nil
                    Task {
                        await Task.detached {
                            try? FileManager.default.copyItem(at: movie, to: file)
                        }.value
                        await finishRecording(file) { true }
                    }
                }.accessibilityIdentifier("capture.fixture")
            }
            #endif
            Picker("拍摄动作", selection: $exercise) {
                ForEach(ImportedExercise.allCases) { Text(plan.title(for: $0)).tag($0) }
            }.pickerStyle(.menu).disabled(busy).accessibilityIdentifier("capture.template")
            if exercise.cameraStation?.voiceStart != nil {
                HeadphoneCoachControls(coach: voice, busy: busy, hasPhoto: trainingPhoto != nil)
            }
            if let station = exercise.cameraStation {
                Text(station.guide).font(.subheadline)
                if plan.name != nil, exercise != plan.suggestion {
                    Text("这段将按「\(exercise.rawValue)」分析，当前训练计划不变。")
                        .font(.footnote).foregroundStyle(Ink.warning)
                }
            } else if scanning {
                if let station {
                    Text("已找到\(station.equipmentName) · \(station.guide)").font(.subheadline)
                } else if let hint = previewHint {
                    Text("\(hint.station.equipmentName) · 让器械边缘贴着橙色虚线").font(.subheadline)
                } else {
                    Text("对准器械，手机会自动找轮廓。拍全身时，确认手脚都在画面内。").font(.subheadline)
                }
                if station != nil || previewHint != nil {
                    Button("换成全身取景") {
                        nextSet = nil
                        bodyOnly = true
                        camera.select(nil)
                    }.disabled(busy)
                }
                Text("当前只保存录像。要分析动作，从上方选择这组练什么。")
                    .font(.footnote).foregroundStyle(Ink.muted)
            } else {
                Text("让头顶和双脚留在四角虚线内，先试做一次，确认手脚活动时不会出画。")
                    .font(.subheadline)
                if bodyOnly && plan.scansForEquipment(exercise) {
                    Button("恢复自动识别器械") {
                        nextSet = nil
                        bodyOnly = false
                        camera.select(nil, scan: true)
                    }.disabled(busy)
                }
                Text("这里只保存录像，回到训练页手动记组。")
                    .font(.footnote).foregroundStyle(Ink.muted).accessibilityIdentifier("capture.manualGuide")
            }
            if camera.state == .denied || camera.state == .unavailable {
                Text(camera.state == .denied ? "需要允许使用相机，才能看到取景画面。" : "没有可用的后置相机，请在 iPhone 上打开。")
                if camera.state == .denied, let url = URL(string: UIApplication.openSettingsURLString) {
                    Button("打开系统设置") { openURL(url) }
                }
            } else if camera.state == .interrupted {
                Text("相机暂时被系统占用。恢复后请重新确认取景。")
            } else if camera.state == .needsRestart {
                Button("重新打开相机") { Task { await camera.resumeAfterInterruption(manual: true) } }
                    .buttonStyle(ActionButton())
            } else {
                ZStack {
                    if camera.showsPreview {
                        CameraPreview(session: camera.session)
                    } else {
                        Color.black
                    }
                    Canvas { context, size in
                        var path = Path()
                        for line in (station ?? previewHint?.station)?.outline ?? PhoneFraming.corners {
                            for (index, p) in line.enumerated() {
                                let point = CGPoint(x: p.x * size.width, y: p.y * size.height)
                                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
                            }
                        }
                        context.stroke(path, with: .color(.black.opacity(0.7)), style: StrokeStyle(lineWidth: 4, dash: [8,5]))
                        context.stroke(path, with: .color(previewHint == nil && (station == nil || aligned || busy) ? Ink.accent : .orange), style: StrokeStyle(lineWidth: 2, dash: [8,5]))
                    }.allowsHitTesting(false)
                    .opacity(camera.state == .saving ? 0 : 1)
                    if let hint = previewHint {
                        VStack {
                            Label(hint.text, systemImage: "viewfinder")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                .padding(.vertical, 8).padding(.horizontal, 12)
                                .background(.black.opacity(0.8), in: Capsule())
                                .accessibilityIdentifier("capture.adjustGuide")
                            Spacer()
                        }.padding(12).allowsHitTesting(false)
                    }
                    if camera.state == .saving {
                        ProgressView("正在检查录像").accessibilityIdentifier("capture.verifying")
                    } else if camera.state == .preparing {
                        #if DEBUG && targetEnvironment(simulator)
                        if CaptureReceipt.testMovie != nil { Text("模拟器取景示意") } else { ProgressView() }
                        #else
                        ProgressView()
                        #endif
                    }
                }.aspectRatio(9.0/16, contentMode: .fit).background(.black)
                if busy {
                    Button(camera.state == .saving ? "正在保存…" : (canRequestAnalysis ? "结束并分析" : "结束并保存录像")) {
                        requestedPhotoID = canRequestAnalysis ? recordingPhotoID : nil
                        voice.finish()
                        camera.stop()
                    }
                        .buttonStyle(ActionButton()).disabled(camera.state == .saving)
                } else {
                    Label(camera.level ? "手机已摆正" : "请竖放手机，调平左右和前后倾角",
                          systemImage: camera.level ? "checkmark.circle" : "level")
                    if let station {
                        Text(camera.outlineReady ? "\(station.equipmentName)已对齐" : camera.framingHint ?? "轮廓覆盖 \(camera.fitPercent)% · 让\(station == .pushup ? "训练垫" : "器械")边缘贴合虚线")
                            .font(.subheadline).foregroundStyle(camera.outlineReady ? Ink.accent : Ink.muted)
                        if aligned && camera.reusedEquipment {
                            Text("机位没变，已沿用上组取景。").font(.footnote).foregroundStyle(Ink.accent)
                        } else {
                            Text("开录前留意手脚是否全程入画。机位不变，下一组自动沿用。")
                                .font(.footnote).foregroundStyle(Ink.muted)
                        }
                    } else if previewHint != nil {
                        Text("虚线变绿后就能开拍。").font(.subheadline).foregroundStyle(Ink.muted)
                    } else {
                        Toggle("已确认整个动作都在画面内", isOn: Binding(
                            get: { camera.fullBody.confirmed }, set: { camera.confirmFullBody($0) }
                        )).disabled(!aligned || !camera.fullBody.fresh(ProcessInfo.processInfo.systemUptime))
                        if camera.fullBody.reused {
                            Text("机位没变，已沿用上组取景。").font(.footnote).foregroundStyle(Ink.accent)
                        }
                    }
                    Button("开始录像") {
                        let generation = camera.previewGeneration
                        camera.message = nil
                        camera.record(station: station, coach: {
                            voice.begin(exercise.cameraStation, photo: trainingPhoto, previous: previousIssue)
                        }) {
                            let destination = reserve()
                            if destination != nil {
                                receipt = nil
                                nextSet = camera.referenceForNextSet()
                            }
                            return destination
                        } save: { file in
                            await finishRecording(file) { camera.stopForSelection(from: generation) }
                        }
                    }.buttonStyle(ActionButton()).disabled(!PhoneFraming.ready(station: station, level: camera.level, outlineReady: camera.outlineReady, confirmed: camera.fullBody.confirmed) || camera.state != .ready)
                    Text("每段最多 3 分钟，静音录像保存在本机。")
                        .font(.footnote).foregroundStyle(Ink.muted)
                }
            }
            if let message = camera.message { Text(message).foregroundStyle(Ink.muted) }
            if !busy, !store.pendingPhoneClips(for: workoutID).isEmpty {
                NavigationLink("查看待保存录像") { ClipLibrary(workoutID: workoutID) }
            }
            if !busy, let clip = receipt?.recording(in: store.clips) {
                NavigationLink {
                    if clip.recordedExerciseName != nil { ClipAnalysisView(clip: clip) }
                    else { ClipPlayer(url: store.clipURL(clip)) }
                } label: {
                    ChoiceRow(title: "刚拍的这组", subtitle: store.analysisLabel(for: clip),
                              icon: "figure.strengthtraining.traditional")
                }.buttonStyle(.plain)
                ClipWorkoutLink(clip: clip)
            }
        }.navigationTitle("三脚架取景")
        .navigationBarBackButtonHidden(busy)
        .interactiveDismissDisabled(busy)
        .onAppear {
            camera.select(station, repeating: nextSet, scan: scanning)
            nextSet = nil
        }
        .onChange(of: exercise) { _, _ in
            nextSet = nil
            bodyOnly = false
            voice.disable()
            camera.select(preset, scan: plan.scansForEquipment(exercise))
        }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureSession.wasInterruptedNotification, object: camera.session).receive(on: DispatchQueue.main)) { _ in
            nextSet = nil
            voice.disable()
            camera.interrupt()
        }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureSession.runtimeErrorNotification, object: camera.session).receive(on: DispatchQueue.main)) { _ in
            nextSet = nil
            voice.disable()
            camera.interrupt(needsRestart: true)
        }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureSession.interruptionEndedNotification, object: camera.session).receive(on: DispatchQueue.main)) { _ in
            if phase == .active { Task { await camera.resumeAfterInterruption() } }
        }
        .task(id: phase) {
            #if DEBUG && targetEnvironment(simulator)
            if CaptureReceipt.testMovie != nil { return }
            #endif
            if phase == .active { await camera.open() }
            else { nextSet = nil; camera.close() }
        }.onDisappear { camera.close() }
    }

    private func reserve() -> URL? {
        requestedPhotoID = nil
        recordingPhotoID = nil
        guard let file = store.reservePhoneClip(station: exercise.station, workoutID: workoutID,
                                                manualMovement: plan.manualName(for: exercise)) else { return nil }
        if workoutID != nil, exercise != .other, exercise != .legPress {
            recordingPhotoID = trainingPhoto?.id
        }
        return file
    }

    private func finishRecording(_ file: URL, stopPreview: () -> Bool) async {
        let preview = ClipPreviewReader(url: file, station: exercise.station)
        if let clip = await store.finishPhoneClip(at: file, preview: preview) {
            camera.message = "已存入本机录像"
            preview.mark("saved")
            let offer = stopPreview()
            if !offer { nextSet = nil }
            receipt = CaptureReceipt(clip, offerSelection: offer, offerPlayback: offer, preview: preview,
                                     directPhotoID: canRequestAnalysis ? requestedPhotoID : nil)
        } else if store.pendingPhoneClips(for: nil).contains(where: { store.clipURL($0) == file }) {
            nextSet = nil
            camera.message = "录像还没存好。请到本机录像里尝试恢复。"
        } else {
            nextSet = nil
            camera.message = "这次没录到可播放的画面，请重新拍摄。"
        }
    }
}

struct ClipLibrary: View {
    @EnvironmentObject private var store: FitnessStore
    @State private var exporting: TrainingClip?
    @State private var deleting: Removal?
    @State private var recordingChanged = false
    var workoutID: UUID?

    struct Removal {
        let clip: TrainingClip
        let pending: Bool

        @MainActor
        func removeIfUnchanged(in store: FitnessStore) -> Bool {
            // Recovery keeps the original ID. Permission to discard an unfinished
            // file must never be treated as permission to delete a recovered movie.
            let waiting = store.pendingPhoneClips(for: nil).first { $0.id == clip.id }
            let saved = store.clips.first { $0.id == clip.id }
            guard !store.busyPhoneClips.contains(clip.id),
                  pending ? (waiting == clip && saved == nil) : (saved == clip && waiting == nil)
            else { return false }
            store.removeClip(clip)
            return true
        }
    }

    private var clips: [TrainingClip] { store.clips.filter { workoutID == nil || $0.workoutID == workoutID } }
    private var pending: [TrainingClip] {
        store.pendingPhoneClips(for: workoutID)
    }
    @State private var retryMessage: String?
    var body: some View {
        Screen {
            if clips.isEmpty && pending.isEmpty {
                EmptyMessage(title: "暂无训练录像", message: "在手机三脚架入口拍一组动作，保存后可在这里回看。", icon: "film")
            }
            ForEach(pending) { clip in
                Panel {
                    Text(clip.displayStation + " · 待保存").font(.headline)
                    Text(clip.date.formatted(date: .abbreviated, time: .shortened))
                    if let source = clip.source, source != .phone {
                        Text("\(source.rawValue) · 只恢复静音画面，无需重新导入。")
                            .font(.footnote).foregroundStyle(Ink.muted)
                    }
                    if store.busyPhoneClips.contains(clip.id) {
                        Text("正在录制或整理片段…")
                    } else {
                        Button("恢复可播放的片段") {
                            Task {
                                if await store.recoverPhoneClip(clip) { retryMessage = "已恢复到本机录像。" }
                                else if clip.source == .gym || clip.source == .owned {
                                    retryMessage = "还没恢复成功。请解锁设备并检查剩余空间，确认原片仍在后再决定是否重新导入。"
                                } else { retryMessage = "暂时无法读取片段。" }
                            }
                        }
                        Button("删除未完成录像", role: .destructive) { deleting = Removal(clip: clip, pending: true) }
                    }
                }
            }
            if let retryMessage { Text(retryMessage).font(.footnote) }
            ForEach(clips) { clip in
                Panel {
                    HStack(spacing: 8) {
                        NavigationLink {
                            ClipPlayer(url: store.clipURL(clip))
                        } label: {
                            ChoiceRow(title: clip.displayStation, subtitle: clip.date.formatted(date: .abbreviated, time: .shortened), icon: "play.circle")
                        }.buttonStyle(.plain)
                        SwiftUI.Menu {
                            Button { exporting = clip } label: {
                                Label("另存到「文件」", systemImage: "square.and.arrow.down")
                            }.accessibilityIdentifier("clip.library.export")
                            Button(role: .destructive) { deleting = Removal(clip: clip, pending: false) } label: {
                                Label("删除录像", systemImage: "trash")
                            }.accessibilityIdentifier("clip.library.delete")
                        } label: {
                            Image(systemName: "ellipsis.circle").font(.title3)
                                .frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .accessibilityLabel("录像选项")
                        .accessibilityIdentifier("clip.library.more")
                    }
                    if clip.recordedExerciseName != nil {
                        NavigationLink {
                            ClipAnalysisView(clip: clip)
                        } label: { Text(store.analysisLabel(for: clip)) }
                        .accessibilityIdentifier("clip.library.analysis")
                    }
                    if let source = clip.source { Text(source.rawValue).font(.caption).foregroundStyle(Ink.muted) }
                    ClipWorkoutLink(clip: clip)
                }
            }
        }.navigationTitle("本机录像")
        .clipFileExport(clip: $exporting)
        .confirmationDialog("从本机删除这段录像？", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), titleVisibility: .visible, presenting: deleting) { request in
            Button("删除", role: .destructive) { recordingChanged = !request.removeIfUnchanged(in: store) }
            Button("取消", role: .cancel) {}
        } message: { request in
            Text(request.clip.displayStation + " · " + request.clip.date.formatted(date: .abbreviated, time: .standard)
                 + (request.pending ? "。删除后无法恢复。" : "。已记的组数和另存的副本会保留。"))
        }
        .alert("录像状态已变化", isPresented: $recordingChanged) {
            Button("知道了") {}
        } message: {
            Text("这次没有删除。请先查看本机录像中的最新状态。")
        }
    }
}

struct ClipPlayer: View {
    let url: URL
    var startTime: Double = 0
    var cue: RepCoaching?
    @State private var positioned = false
    @State private var player: AVPlayer?
    var body: some View {
        VideoPlayer(player: player).onAppear {
            let video = AVPlayer(url: url)
            player = video
            if startTime > 0 {
                let target = startTime
                video.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                           toleranceBefore: .zero, toleranceAfter: .zero) { finished in
                    Task { @MainActor in
                        guard player === video, finished, abs(video.currentTime().seconds - target) <= 0.035 else { return }
                        positioned = true
                    }
                }
            }
        }
            .safeAreaInset(edge: .bottom) {
                if let cue {
                    VStack(alignment: .leading, spacing: 6) {
                        if positioned {
                            Text("第 \(cue.index + 1) 次 · 提示位置 \(cue.time.formatted(.number.precision(.fractionLength(2)))) 秒")
                                .foregroundStyle(Ink.accent).accessibilityIdentifier("coach.position")
                        }
                        Text(cue.observation)
                        Text(cue.guidance).foregroundStyle(Ink.muted)
                    }.font(.subheadline).padding().frame(maxWidth: .infinity, alignment: .leading)
                        .background(Ink.background)
                }
            }
            .onDisappear { player?.pause(); player = nil; positioned = false }
            .navigationTitle("回看训练")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let cue {
                    ToolbarItem(placement: .primaryAction) {
                        MovementReminderButton(action: TrainingReview.Action(cue.exercise, "次"),
                                               placement: .replay, idea: cue.next)
                    }
                }
            }
    }
}
