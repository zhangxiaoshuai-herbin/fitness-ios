import AVKit
import SwiftUI

@MainActor
struct PhoneCaptureView: View {
    @EnvironmentObject private var store: FitnessStore
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @StateObject private var camera = PhoneCamera()
    @Binding private var standalonePhoto: TrainingPhotoLock?
    @State private var photoRequest: TripodPhoto?


    // The only geometry kept is the original torso rectangle, scoped to
    // this view and the current photo. No still or timer goes to storage.
    private struct ReturnSpot {
        let scope: TripodShutter.Scope
        let box: CGRect
    }
    @State private var spot: ReturnSpot?
    @State private var shutter: TripodShutter?
    @State private var secondsLeft = 0
    private var clock: Double { ProcessInfo.processInfo.systemUptime }
    private var timerScope: TripodShutter.Scope? {
        guard phase == .active, !busy, photoRequest == nil, receipt?.reviewing != true,
              let id = workoutID, store.data.workoutDraft?.id == id,
              let photo = trainingPhoto, let position = camera.timedPosition,
              exercise != .other, exercise != .legPress else { return nil }
        return .init(workout: id, photo: photo.id, framing: position, movement: exercise.rawValue)
    }
    private var returnSpot: ReturnSpot? {
        guard let spot, let scope = timerScope, scope.workout == spot.scope.workout,
              scope.photo == spot.scope.photo, scope.movement == spot.scope.movement else { return nil }
        if scope == spot.scope { return spot }
        // Returning from a saved take opens a fresh AVCaptureSession.
        // Only an explicitly carried and rechecked reference can bridge it.
        if let prior = precedingClipID, prior == receipt?.id, continueSet {
            return ReturnSpot(scope: scope, box: spot.box)
        }
        return nil
    }
    private func arm(_ reference: ReturnSpot) {
        camera.message = nil
        spot = reference
        secondsLeft = 5
        shutter = TripodShutter(scope: reference.scope, anchor: reference.box, tapped: clock)
    }
    private func cancelTimer(_ reason: String? = nil) {
        shutter = nil
        secondsLeft = 0
        if let reason { camera.message = reason }
    }

    private func checkTimer(_ token: UUID) async {
        guard var gate = shutter, gate.id == token, let photo = trainingPhoto else { return }
        let reader = TripodReader()
        let missed = "还没开录。请站回照片里的位置，确认机位后再试。"
        while !Task.isCancelled && shutter?.id == token {
            let requested = clock
            guard gate.active(timerScope, now: requested) else { cancelTimer(missed); return }
            do {
                let sample = try await observation(reader: reader, photo: photo, elapsed: requested - gate.tapped)
                guard !Task.isCancelled, shutter?.id == token else { return }
                switch gate.observe(sample, current: timerScope, requested: requested, now: clock) {
                case .cancel:
                    cancelTimer("画面或人员有变化，已取消开拍。")
                    return
                case .start:
                    guard gate.scope == timerScope, clock - gate.tapped < 8.5 else { cancelTimer(missed); return }
                    cancelTimer()
                    #if DEBUG && targetEnvironment(simulator)
                    if let movie = CaptureReceipt.testMovie { saveFixture(movie); return }
                    #endif
                    startRecording()
                    return
                case .wait:
                    try await Task.sleep(for: .milliseconds(requested - gate.tapped < 4.6 ? 220 : 110))
                }
            } catch {
                if !Task.isCancelled && shutter?.id == token { cancelTimer(missed) }
                return
            }
        }
    }

    private func observation(reader: TripodReader, photo: TrainingPhotoLock,
                             elapsed: Double) async throws -> TripodShutter.Observation {
        #if DEBUG && targetEnvironment(simulator)
        if let movie = CaptureReceipt.testMovie {
            let fixture = ClipPreviewReader(url: movie, station: GymStation.rack.rawValue)
            let frame = try await fixture.decode(at: min(0.30, max(0, elapsed - 5)))
            return await reader.compare(try await fixture.identify(frame), with: photo.appearance)
        }
        #endif
        let image = try await camera.trainingPhoto()
        return try await reader.read(image, matching: photo.appearance)
    }

    private func showTime(_ token: UUID) async {
        guard let gate = shutter, gate.id == token else { return }
        while !Task.isCancelled && shutter?.id == token {
            guard gate.active(timerScope, now: clock) else {
                cancelTimer("未开录，请核对取景和站位。")
                return
            }
            let value = max(0, Int(ceil(gate.tapped + 5 - clock)))
            if secondsLeft != value { secondsLeft = value }
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
        }
    }

    private struct TripodPhoto: Identifiable {
        let id = UUID()
        let workout: UUID?
        let generation: UUID
    }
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
    // Exists only while continuing from the preceding phone result.
    @State private var precedingClipID: UUID?
    @State private var recordingPhotoID: UUID?
    @State private var requestedPhotoID: UUID?

    private var canRequestAnalysis: Bool {
        recordingPhotoID != nil && recordingPhotoID == trainingPhoto?.id && phase == .active
    }
    private let done: () -> Void
    private let initialWorkoutID: UUID?
    private var workoutID: UUID? { initialWorkoutID ?? store.data.workoutDraft?.id }

    init(workoutID: UUID?, plan: CapturePlan, standalonePhoto: Binding<TrainingPhotoLock?>, done: @escaping () -> Void) {
        _standalonePhoto = standalonePhoto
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
                cancelTimer()
                if receipt?.reviewing != true { nextSet = nil; precedingClipID = nil; spot = nil }
                voice.disable()
                camera.muteCoach()
            }
            .onChange(of: phase) { _, next in
                if next != .active { cancelTimer(); spot = nil; photoRequest = nil; nextSet = nil; precedingClipID = nil; voice.disable(); recordingPhotoID = nil; requestedPhotoID = nil }
            }
            .onChange(of: workoutID) { _, _ in cancelTimer(); spot = nil; photoRequest = nil; nextSet = nil; precedingClipID = nil; camera.select(preset, scan: scanning) }
            .sheet(item: $photoRequest) { shot in
                TrainingPhotoCamera(tripod: camera, offersTimer: shot.workout != nil) { appearance, box, timed in
                    guard photoRequest?.id == shot.id, phase == .active, !busy,
                          camera.previewGeneration == shot.generation, workoutID == shot.workout else { return false }
                    let photo = TrainingPhotoLock(workoutID: shot.workout, appearance: appearance)
                    if let id = shot.workout {
                        let reference = box.flatMap { rect in
                            camera.timedPosition.map { position in
                                ReturnSpot(scope: .init(workout: id, photo: photo.id, framing: position,
                                                        movement: exercise.rawValue), box: rect)
                            }
                        }
                        guard !timed || reference != nil, store.setTrainingLock(photo, for: id) else { return false }
                        spot = reference
                        if timed, let reference { arm(reference) }
                        return true
                    }
                    standalonePhoto = photo
                    return true
                }
            }
            .onChange(of: trainingPhoto?.id) { _, id in
                if id != spot?.scope.photo { cancelTimer(); spot = nil }
                precedingClipID = nil
                voice.disable()
            }
            .onChange(of: voice.recordingID) { old, new in
                if old != nil && new == nil { camera.muteCoach() }
            }
            .onChange(of: camera.state) { old, new in
                if old == .recording && new == .saving { voice.finish() }
            }
    }

    @ViewBuilder private var content: some View {
        if let receipt, receipt.reviewing, let clip = receipt.recording(in: store.clips) {
            SavedCaptureView(clip: clip, next: {
                precedingClipID = clip.confirmedRepetitions == nil ? nil : clip.id
                self.receipt?.continueCapturing()
            }, done: done, preview: receipt.preview, directPhotoID: receipt.directPhotoID,
               precedingClipID: precedingClipID)
                .id(clip.id)
        } else {
            capture
        }
    }

    private var canRecord: Bool {
        photoRequest == nil && camera.state == .ready && PhoneFraming.ready(
            station: station, level: camera.level, outlineReady: camera.outlineReady,
            confirmed: camera.fullBody.confirmed
        )
    }

    private var continueSet: Bool {
        canRecord && (station == nil ? camera.fullBody.reused : camera.reusedEquipment)
    }

    @State private var settingsHeight: CGFloat = 0
    @State private var instructionsHeight: CGFloat = 0

    private var capture: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 8) {
                        settings
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { settingsHeight = $0 }
                    finder(available: proxy.size)
                    if !busy {
                        VStack(alignment: .leading, spacing: 6) {
                            instructions.font(.subheadline)
                            Text("每段最多 3 分钟，静音录像保存在本机。")
                                .font(.footnote).foregroundStyle(Ink.muted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { instructionsHeight = $0 }
                        savedClips
                    }
                }
                .disabled(shutter != nil)
                .frame(maxWidth: 540)
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if busy || camera.state == .ready || camera.state == .preparing {
                controls
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                    .background(Ink.background)
            }
        }
        .background(Ink.background.ignoresSafeArea())
        .foregroundStyle(Ink.text)
        .navigationTitle(busy ? exercise.rawValue : "三脚架取景")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(busy)
        .interactiveDismissDisabled(busy)
        .onAppear {
            camera.select(station, repeating: nextSet, scan: scanning)
            nextSet = nil
        }
        .task(id: timerID) { [timerID] in
            if let timerID { await checkTimer(timerID) }
        }
        .task(id: timerID) { [timerID] in
            if let timerID { await showTime(timerID) }
        }
        .onChange(of: exercise) { _, _ in
            cancelTimer()
            spot = nil
            nextSet = nil
            precedingClipID = nil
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
        }.onDisappear { cancelTimer(); camera.close() }
    }

    private var timerID: UUID? { photoRequest == nil ? shutter?.id : nil }

    #if DEBUG && targetEnvironment(simulator)
    private func saveFixture(_ movie: URL) {
        guard let file = reserve() else { return }
        let saveOnly = ProcessInfo.processInfo.environment["FITNESS_UI_TEST_SAVE_ONLY"] == "1"
        requestedPhotoID = canRequestAnalysis && !saveOnly ? recordingPhotoID : nil
        Task {
            await Task.detached {
                try? FileManager.default.copyItem(at: movie, to: file)
            }.value
            await finishRecording(file) { true }
        }
    }
    #endif

    @ViewBuilder private var settings: some View {
        #if DEBUG && targetEnvironment(simulator)
        if let movie = CaptureReceipt.testMovie {
            Button("用当前动作保存样片") {
                saveFixture(movie)
            }.accessibilityIdentifier("capture.fixture")
        }
        #endif
        if !busy {
            ViewThatFits(in: .horizontal) {
                HStack { movementChoice; Spacer(minLength: 6); photoAction }
                VStack(alignment: .leading) { movementChoice; photoAction }
            }
        }
        if exercise.cameraStation?.voiceStart != nil {
            HeadphoneCoachControls(coach: voice, busy: busy, hasPhoto: trainingPhoto != nil)
        }
    }

    private var movementChoice: some View {
        Picker("拍摄动作", selection: $exercise) {
            ForEach(ImportedExercise.allCases) { Text(plan.title(for: $0)).tag($0) }
        }.pickerStyle(.menu).frame(minHeight: 44).accessibilityIdentifier("capture.template")
    }

    private var canTakePhoto: Bool {
        #if DEBUG && targetEnvironment(simulator)
        if CaptureReceipt.testMovie != nil && ProcessInfo.processInfo.environment["FITNESS_UI_TEST_PHOTO"] == "1" {
            return true
        }
        #endif
        return camera.state == .ready
    }

    @ViewBuilder private var photoAction: some View {
        if exercise != .other && exercise != .legPress {
            if trainingPhoto == nil {
                Button {
                    guard canTakePhoto, phase == .active, !busy else { return }
                    photoRequest = TripodPhoto(workout: workoutID, generation: camera.previewGeneration)
                } label: {
                    Label("拍照锁定 · 5 秒", systemImage: "person.crop.rectangle")
                        .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                }.disabled(!canTakePhoto).accessibilityIdentifier("capture.lockPhoto")
            } else {
                Button("已锁定 · 解除") {
                    if let id = workoutID { store.setTrainingLock(nil, for: id) }
                    else { standalonePhoto = nil }
                }.font(.subheadline).frame(minHeight: 44).accessibilityIdentifier("capture.releasePhoto")
            }
        }
    }

    @ViewBuilder private var instructions: some View {
        if let station = exercise.cameraStation {
            Text(station.guide).accessibilityIdentifier("capture.placement")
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
                Text("让器械完整入镜，手机会自动寻找轮廓。").font(.subheadline)
            }
            if station != nil || previewHint != nil {
                Button("换成全身取景") {
                    nextSet = nil
                    bodyOnly = true
                    camera.select(nil)
                }.frame(minHeight: 44)
            }
            Text("想看分析，先在上方选动作。")
                .font(.footnote).foregroundStyle(Ink.muted)
        } else {
            Text("让头顶和双脚留在四角虚线内，先试做一次，确认手脚活动时不会出画。")
                .font(.subheadline)
            if bodyOnly && plan.scansForEquipment(exercise) {
                Button("恢复自动识别器械") {
                    nextSet = nil
                    bodyOnly = false
                    camera.select(nil, scan: true)
                }.frame(minHeight: 44)
            }
            Text("这里只保存录像，回到训练页手动记组。")
                .font(.footnote).foregroundStyle(Ink.muted).accessibilityIdentifier("capture.manualGuide")
        }
    }

    @ViewBuilder private var savedClips: some View {
        if !store.pendingPhoneClips(for: workoutID).isEmpty {
            NavigationLink("查看待保存录像") { ClipLibrary(workoutID: workoutID) }
        }
        if let clip = receipt?.recording(in: store.clips) {
            NavigationLink {
                if clip.recordedExerciseName != nil { ClipAnalysisView(clip: clip) }
                else { ClipPlayer(url: store.clipURL(clip)) }
            } label: {
                ChoiceRow(title: "刚拍的这组", subtitle: store.analysisLabel(for: clip),
                          icon: "figure.strengthtraining.traditional")
            }.buttonStyle(.plain)
            ClipWorkoutLink(clip: clip)
        }
    }

    @ViewBuilder private func finder(available: CGSize) -> some View {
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
                if shutter != nil {
                    Text(secondsLeft > 0 ? "\(secondsLeft)" : "正在核对")
                        .font(.system(size: secondsLeft > 0 ? 64 : 22, weight: .bold, design: .rounded))
                        .monospacedDigit().foregroundStyle(Ink.accent)
                        .padding(22).background(.black.opacity(0.75), in: Capsule())
                        .accessibilityIdentifier("capture.countdown")
                } else if camera.state == .saving {
                    ProgressView("正在检查录像").accessibilityIdentifier("capture.verifying")
                } else if camera.state == .preparing {
                    #if DEBUG && targetEnvironment(simulator)
                    if CaptureReceipt.testMovie != nil { Text("模拟器取景示意").accessibilityIdentifier("capture.mockPreview") } else { ProgressView() }
                    #else
                    ProgressView()
                    #endif
                }
            }
            // Keep the complete 9:16 preview and its normalized guide in the
            // same rectangle, even when the bottom controls need extra space.
            .frame(width: finderWidth(available), height: finderWidth(available) * 16 / 9)
            .background(.black)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .frame(maxWidth: .infinity)
        }
    }

    private func finderWidth(_ available: CGSize) -> CGFloat {
        // Measure only siblings with a fixed column width. The preview
        // can resize without feeding back into either text measurement.
        let gaps: CGFloat = busy ? 10 : 20
        let reserved = settingsHeight + (busy ? 0 : instructionsHeight) + gaps + 16
        let height = max(240, available.height - reserved)
        return max(1, min(540, available.width - 32, height * 9 / 16))
    }

    @ViewBuilder private var framingStatus: some View {
        if let message = camera.message {
            Text(message).foregroundStyle(Ink.warning)
        }
        if camera.state == .preparing {
            Label("正在打开相机", systemImage: "camera")
        } else if !camera.level {
            Label("请竖放手机，调平左右和前后倾角", systemImage: "level")
                .foregroundStyle(Ink.warning)
        } else if continueSet {
            Label("机位没变，已沿用上组取景。", systemImage: "checkmark.circle.fill")
                .foregroundStyle(Ink.accent)
        } else if let station {
            if camera.outlineReady {
                Label("\(station.equipmentName)已对齐，留意手脚别出画。", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Ink.accent)
            } else {
                Label(camera.framingHint ?? "让\(station.equipmentName)边缘贴合虚线 · \(camera.fitPercent)%",
                      systemImage: "viewfinder")
                    .foregroundStyle(Ink.warning)
            }
        } else if previewHint != nil {
            Text("虚线变绿后就能开拍。")
        }
        if camera.state == .ready && station == nil && previewHint == nil {
            Toggle("已确认整个动作都在画面内", isOn: Binding(
                get: { camera.fullBody.confirmed }, set: { camera.confirmFullBody($0) }
            )).disabled(!aligned || !camera.fullBody.fresh(ProcessInfo.processInfo.systemUptime))
                .tint(Ink.accent)
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 8) {
            if shutter != nil {
                Text(secondsLeft > 0 ? "回到照片里的位置站稳，等录像计时开始。" : "正在核对本人和机位，还没开录。")
                    .font(.subheadline)
                Button("取消开拍") { cancelTimer() }
                    .buttonStyle(ActionButton(prominent: false)).accessibilityIdentifier("capture.cancelTimer")
            } else if busy {
                if camera.state == .recording {
                    if let clock = camera.captureClock {
                        TakeTimer(clock: clock)
                    } else {
                        Text("正在启动录像…").font(.subheadline)
                    }
                }
                Button(camera.state == .saving ? "正在保存…" : (canRequestAnalysis ? "结束并分析" : "结束并保存录像")) {
                    requestedPhotoID = canRequestAnalysis ? recordingPhotoID : nil
                    voice.finish()
                    camera.stop()
                }
                .buttonStyle(ActionButton()).disabled(camera.state == .saving)
                .accessibilityIdentifier("capture.stop")
            } else {
                framingStatus.font(.subheadline.weight(.medium))
                HStack(spacing: 10) {
                    if let reference = returnSpot {
                        Button("延时 5 秒") {
                            guard shutter == nil, returnSpot?.scope == reference.scope else { return }
                            arm(reference)
                        }
                        .buttonStyle(ActionButton(prominent: false))
                        .accessibilityIdentifier("capture.timed")
                    }
                    Button(continueSet ? "录下一组" : "开始录像") { startRecording() }
                        .buttonStyle(ActionButton(prominent: canRecord))
                        .disabled(!canRecord)
                        .accessibilityIdentifier("capture.record")
                }
            }
        }
        .frame(maxWidth: 540, alignment: .leading)
    }

    private func startRecording() {
        guard canRecord, phase == .active, shutter == nil else { return }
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
            camera.message = nil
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

private struct TakeTimer: View {
    let clock: CaptureClock

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { _ in
            let seconds = clock.elapsed(at: ProcessInfo.processInfo.systemUptime)
            HStack(spacing: 10) {
                Circle().fill(.red).frame(width: 10, height: 10)
                Text(CaptureClock.label(seconds))
                    .font(.system(size: 46, weight: .semibold, design: .rounded))
                    .foregroundStyle(seconds >= CaptureClock.limit - 15 ? Ink.warning : Ink.text)
                Text("/ " + CaptureClock.label(CaptureClock.limit))
                    .font(.headline).foregroundStyle(Ink.muted)
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("已录制 \(seconds) 秒，最多 \(CaptureClock.limit) 秒")
            .accessibilityIdentifier("capture.elapsed")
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

private actor TripodReader {
    func read(_ image: CGImage, matching appearance: TrainingAppearance) throws -> TripodShutter.Observation {
        let frame = try ClipPoseReader.trainingPortrait(image, requireSolo: true)
        return compare(frame, with: appearance)
    }

    func compare(_ frame: PoseFrame, with appearance: TrainingAppearance) -> TripodShutter.Observation {
        if frame.people.isEmpty { return .empty }
        guard frame.people.count == 1, frame.association.isDistinct(0) else { return .ambiguous }
        guard appearance.match(in: frame) == 0 else { return .empty }
        return .wearer(frame.people[0].box)
    }
}
