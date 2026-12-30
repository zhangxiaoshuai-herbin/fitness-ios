import SwiftUI
import AVFoundation

/// A session hint, not an identity. For a standalone recording the hint lives
/// only in the capture sheet's environment, never in the library or saved run.
struct TrainingPhotoLock: Identifiable, Equatable {
    let id = UUID()
    let workoutID: UUID?
    let appearance: TrainingAppearance
    var created = Date.now

    func applies(to clip: TrainingClip) -> Bool {
        clip.workoutID == workoutID && clip.date >= created && clip.canOfferFirstAnalysis
    }
}

private struct CapturePhotoKey: EnvironmentKey {
    static let defaultValue: TrainingPhotoLock? = nil
}

extension EnvironmentValues {
    var capturePhoto: TrainingPhotoLock? {
        get { self[CapturePhotoKey.self] }
        set { self[CapturePhotoKey.self] = newValue }
    }
}

struct TrainingPhotoEntry: View {
    @EnvironmentObject private var store: FitnessStore
    let workoutID: UUID?
    @Binding var standalone: TrainingPhotoLock?
    @State private var presenting = false

    private var current: TrainingPhotoLock? {
        if let workoutID { return store.trainingLock.flatMap { $0.workoutID == workoutID ? $0 : nil } }
        return standalone
    }

    var body: some View {
        HStack(spacing: 10) {
            Button { presenting = true } label: {
                HStack(spacing: 12) {
                    Image(systemName: current == nil ? "person.crop.rectangle" : "person.crop.circle.badge.checkmark")
                        .font(.title2).foregroundStyle(Ink.accent)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(current == nil ? "拍照锁定本人" : "已锁定本人 · 重拍")
                            .font(.headline).foregroundStyle(Ink.text)
                        Text(current == nil ? "拍一次，后面几组自动帮你选人" :
                                (workoutID == nil ? "关闭拍摄页后自动解除" : "本次训练结束后自动解除"))
                            .font(.footnote).foregroundStyle(Ink.muted)
                    }
                    Spacer(minLength: 0)
                    if current == nil { Image(systemName: "chevron.right").font(.caption.bold()) }
                }
                .frame(minHeight: 50).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(current == nil ? "photo.open" : "photo.retake")
            if current != nil {
                Button("解除") { _ = update(nil) }
                    .frame(minWidth: 46, minHeight: 44).accessibilityIdentifier("photo.unlock")
            }
        }
        .sheet(isPresented: $presenting) {
            TrainingPhotoCamera { reference, _, _ in
                update(TrainingPhotoLock(workoutID: workoutID, appearance: reference))
            }
        }
    }

    private func update(_ lock: TrainingPhotoLock?) -> Bool {
        if let workoutID { return store.setTrainingLock(lock, for: workoutID) }
        standalone = lock
        return true
    }
}

private actor PortraitReader {
    func frame(_ image: CGImage) throws -> PoseFrame {
        try ClipPoseReader.trainingPortrait(image)
    }
    func describe(_ frame: PoseFrame, person: Int) -> TrainingAppearance? {
        guard frame.association.isDistinct(person) else { return nil }
        return TrainingAppearance(frame: frame, person: person)
    }
}

@MainActor
struct TrainingPhotoCamera: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @StateObject private var camera: PhoneCamera
    private let onTripod: Bool
    @State private var still: PoseFrame?
    @State private var selection: Int?
    @State private var request: UUID?
    @State private var confirming = false
    @State private var remaining = 0
    @State private var issue: String?
    @State private var retry = UUID()
    @State private var timed = false
    @State private var photoPosition: UUID?
    private let offersTimer: Bool
    let accept: (TrainingAppearance, CGRect?, Bool) -> Bool

    private var soloBox: CGRect? {
        guard offersTimer, let photoPosition, camera.timedPosition == photoPosition,
              let still, still.people.count == 1, selection == 0, still.association.isDistinct(0)
        else { return nil }
        return still.people[0].box
    }

    // The tripod already owns a running rear camera and its preview. Reuse
    // that session for the still. Only the standalone sheet owns its lifecycle.
    init(tripod: PhoneCamera? = nil, offersTimer: Bool = false,
         accept: @escaping (TrainingAppearance, CGRect?, Bool) -> Bool) {
        self.offersTimer = offersTimer
        _camera = StateObject(wrappedValue: tripod ?? PhoneCamera())
        onTripod = tripod != nil
        // Start with a single request, before either presentation task runs.
        // A replaced task must never consume or clear the next shot's token.
        _request = State(initialValue: tripod == nil ? nil : UUID())
        self.accept = accept
    }

    var body: some View {
        NavigationStack {
            Screen {
                if let still {
                    Text(still.people.isEmpty ? "没看清楚，请再拍一次。" :
                        (selection == nil ? "点一下你身上的编号。" : "绿框里是你吗？"))
                        .font(.title3.bold())
                    if onTripod, still.people.count == 1, selection == 0 {
                        soloPreview(still)
                        if soloBox != nil {
                            Text("回到照片里的位置站稳，等录像计时开始再做动作。")
                                .font(.subheadline)
                        }
                    } else {
                        TrainingPersonPicker(frame: still, selected: selection) { index in
                            selection = selection == index ? nil : index
                            issue = nil
                        }.disabled(confirming)
                    }
                } else if onTripod {
                    Text(remaining > 0 ? "\(remaining) 秒后拍照，肩膀和大腿都要入镜" : (request == nil ? "站到训练的位置，让肩膀和大腿入镜。" : "正在确认画面…"))
                        .font(.headline).monospacedDigit()
                } else {
                    Text("把手机架好，站到准备训练的位置。")
                        .font(.headline)
                    Text("让肩膀、上衣和大腿都入镜，尽量和旁人站开。")
                        .font(.subheadline).foregroundStyle(Ink.muted)
                    viewfinder
                }
                if let issue {
                    Text(issue).foregroundStyle(Ink.warning).accessibilityIdentifier("photo.issue")
                }
                Text("只在这台手机上比对穿着，不识别人脸，不保存这张照片。换衣服后可以重拍。")
                    .font(.footnote).foregroundStyle(Ink.muted)
            }
            .navigationTitle("拍照锁定本人").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { clear(); dismiss() }.accessibilityIdentifier("photo.cancel")
                }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 10) { controls }
                    .padding(.horizontal, 20).padding(.vertical, 10).background(Ink.background)
            }
        }
        .presentationDetents(onTripod && still == nil && issue == nil ? [.height(260)] : [.large])
        .task(id: retry) { await openCamera() }
        .task(id: request) { [request] in
            if let request { await snapshot(request) }
        }
        .task(id: confirming) { if confirming { await confirm() } }
        .onChange(of: phase) { _, next in
            if next == .active {
                if !onTripod && still == nil { retry = UUID() }
            } else {
                clear()
                if onTripod { dismiss() }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureSession.wasInterruptedNotification,
            object: camera.session).receive(on: DispatchQueue.main)) { _ in interrupted() }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureSession.runtimeErrorNotification,
            object: camera.session).receive(on: DispatchQueue.main)) { _ in interrupted() }
        .onDisappear { clear() }
    }

    private func soloPreview(_ frame: PoseFrame) -> some View {
        let box = frame.people[0].box
        return Image(decorative: frame.image, scale: 1)
            .resizable().aspectRatio(contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Ink.accent, lineWidth: 3)
                        .frame(width: box.width * proxy.size.width, height: box.height * proxy.size.height)
                        .position(x: box.midX * proxy.size.width, y: (1 - box.midY) * proxy.size.height)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("已自动选中画面中的一人，请确认是本人")
            .accessibilityIdentifier("photo.solo")
    }

    @ViewBuilder private var viewfinder: some View {
        if usingSample {
            Label("模拟器样片 · 测试取景", systemImage: "film")
        } else if camera.state == .unavailable || camera.state == .denied {
            Text(camera.state == .denied ? "请在系统设置中允许使用相机。" : "后置相机不可用，可以拍完后手动点选。")
            if camera.state == .denied, let url = URL(string: UIApplication.openSettingsURLString) {
                Button("打开系统设置") { openURL(url) }
            }
        } else {
            ZStack {
                if camera.showsPreview { CameraPreview(session: camera.session) }
                else { Color.black }
                if remaining > 0 {
                    Text("\(remaining)").font(.system(size: 70, weight: .bold, design: .rounded))
                        .monospacedDigit().foregroundStyle(Ink.accent)
                        .padding(28).background(.black.opacity(0.56), in: Circle())
                } else if camera.state == .preparing || request != nil {
                    ProgressView()
                }
            }
            .aspectRatio(9.0/16, contentMode: .fit).frame(maxHeight: 440)
            .frame(maxWidth: .infinity).background(.black).clipShape(RoundedRectangle(cornerRadius: 18))
        }
    }

    @ViewBuilder private var controls: some View {
        if still != nil {
            HStack(spacing: 18) {
                Button("重拍") {
                    clear()
                    issue = nil
                    if onTripod { request = UUID() }
                    else { retry = UUID() }
                }
                    .frame(minWidth: 54, minHeight: 44).disabled(confirming)
                    .accessibilityIdentifier("photo.again")
                Button(confirming && !timed ? "正在确认…" : (soloBox == nil ? "是我，锁定本人" : "只锁定，稍后拍")) {
                    timed = false
                    confirming = true
                }
                    .buttonStyle(ActionButton(prominent: soloBox == nil)).disabled(selection == nil || confirming)
                    .opacity(selection == nil ? 0.45 : 1).accessibilityIdentifier("photo.confirm")
            }
            if soloBox != nil {
                Button(confirming && timed ? "正在确认…" : "是我，5 秒后录") {
                    timed = true
                    confirming = true
                }
                .buttonStyle(ActionButton()).disabled(confirming)
                .accessibilityIdentifier("photo.timed")
            }
        } else if request != nil {
            Button(remaining > 0 ? "取消倒计时" : "取消这次拍摄") {
                request = nil; remaining = 0
                if onTripod { dismiss() }
            }.buttonStyle(ActionButton(prominent: false)).accessibilityIdentifier("photo.stop")
        } else if camera.state == .needsRestart || camera.state == .unavailable {
            Button("重新打开相机") { retry = UUID() }.buttonStyle(ActionButton())
        } else {
            Button(usingSample ? "用样片拍照" : "5 秒后拍照") {
                issue = nil
                request = UUID()
            }.buttonStyle(ActionButton()).disabled(!usingSample && camera.state != .ready)
                .accessibilityIdentifier("photo.take")
        }
    }

    private var usingSample: Bool {
        #if DEBUG && targetEnvironment(simulator)
        if CaptureReceipt.testMovie != nil && ProcessInfo.processInfo.environment["FITNESS_UI_TEST_PHOTO"] == "1" { return true }
        #endif
        return false
    }

    private func openCamera() async {
        guard !onTripod, !usingSample, phase == .active, still == nil else { return }
        await camera.open()
    }

    private func snapshot(_ token: UUID) async {
        guard !Task.isCancelled, phase == .active, request == token else { return }
        defer { if request == token { request = nil; remaining = 0 } }
        do {
            #if DEBUG && targetEnvironment(simulator)
            if usingSample, let movie = CaptureReceipt.testMovie {
                let reader = ClipPreviewReader(url: movie, station: GymStation.rack.rawValue)
                let sample = try await reader.decode(at: 0)
                guard !Task.isCancelled, token == request, phase == .active else { return }
                let frame = try await reader.identify(sample)
                guard !Task.isCancelled, token == request, phase == .active else { return }
                photoPosition = camera.timedPosition
                present(frame)
                return
            }
            #endif
            for seconds in (1...5).reversed() {
                try Task.checkCancellation()
                guard request == token, phase == .active else { return }
                remaining = seconds
                try await Task.sleep(for: .seconds(1))
            }
            remaining = 0
            photoPosition = camera.timedPosition
            let image = try await camera.trainingPhoto()
            try Task.checkCancellation()
            let frame = try await PortraitReader().frame(image)
            guard !Task.isCancelled, token == request, phase == .active else { return }
            present(frame)
        } catch {
            guard !Task.isCancelled, token == request else { return }
            issue = ClipAnalysisFailure.isPoseUnavailable(error)
                ? "系统暂时无法启动人体识别。可以先录像，稍后再分析。"
                : "没拍清楚，请重新拍一张。也可以退出后手动点选。"
        }
    }

    private func present(_ frame: PoseFrame) {
        if !onTripod { camera.close() }
        still = frame
        selection = frame.people.count == 1 && frame.association.isDistinct(0) ? 0 : nil
        if frame.people.isEmpty { issue = "往后站一点，让肩膀到膝盖都在画面里。" }
    }

    private func confirm() async {
        guard let still, let selection, phase == .active else { confirming = false; return }
        let descriptor = await PortraitReader().describe(still, person: selection)
        guard !Task.isCancelled, confirming, phase == .active, selection == self.selection else { return }
        confirming = false
        guard let descriptor else { issue = "没看清穿着。请站到亮一点的地方，露出肩膀和大腿再拍。"; return }
        guard !timed || soloBox != nil else { issue = "机位有变化，请重新取景。"; return }
        guard accept(descriptor, soloBox, timed) else { issue = "请返回本次训练，重新确认取景。"; return }
        clear()
        dismiss()
    }

    private func interrupted() {
        if onTripod { clear(); dismiss(); return }
        guard still == nil, phase == .active else { return }
        request = nil
        remaining = 0
        issue = "相机被打断，请重新打开再拍。"
        camera.interrupt(needsRestart: true)
    }

    private func clear() {
        request = nil
        confirming = false
        remaining = 0
        still = nil
        timed = false
        photoPosition = nil
        selection = nil
        if !onTripod { camera.close() }
    }
}
