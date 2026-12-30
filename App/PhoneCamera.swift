import AVFoundation
import CoreMotion
import SwiftUI
import UIKit

@MainActor
final class PhoneCamera: ObservableObject {
    enum State: Equatable { case preparing, denied, unavailable, interrupted, needsRestart, ready, recording, saving }
    @Published private(set) var state: State = .preparing
    // A return to the same angle after a movement is a new position.
    // A timer may never use an alignment that was lost and reacquired.
    private(set) var positionID = UUID()
    @Published private(set) var level = false {
        didSet { if oldValue && !level { positionID = UUID() } }
    }
    @Published private(set) var mirroredGuide = false
    @Published private(set) var outlineReady = false {
        didSet { if oldValue && !outlineReady { positionID = UUID() } }
    }
    @Published private(set) var fitPercent = 0
    @Published private(set) var framingHint: String?
    @Published var message: String?
    private let driver = CameraSessionDriver()
    var session: AVCaptureSession { driver.session }
    var showsPreview: Bool { state == .ready || state == .recording }

    private let motion = CMMotionManager()
    private var lifecycle = CameraLifecycle()
    private var outline = CameraSampleWindow()
    private var tilt = CameraSampleWindow()
    private var displayedStation: GymStation?
    private var usesFullBody = false
    private var scanForEquipment = false
    @Published private(set) var automaticGuide: GymStation?
    @Published private(set) var previewHint: EquipmentHint?
    private var hintHold = EquipmentHintHold()
    private var rescan = EquipmentRescan()

    private func clearPreviewHint() {
        hintHold = EquipmentHintHold()
        if previewHint != nil { previewHint = nil }
    }

    // A reference belongs to one uninterrupted capture view. It is passed
    // through the saved-clip screen explicitly, never retained by the driver.
    struct Reference {
        let body: FullBodyFraming.Reference?
        let equipment: EquipmentHold?
    }
    private var nextSet: Reference?
    private var equipment = EquipmentHold()
    @Published private(set) var reusedEquipment = false

    func referenceForNextSet() -> Reference? {
        let now = ProcessInfo.processInfo.systemUptime
        guard state == .ready, level, tilt.fresh(at: now), outline.fresh(at: now) else { return nil }
        if usesFullBody { return Reference(body: fullBody.reference(now: now), equipment: nil) }
        guard outlineReady else { return nil }
        return Reference(body: nil, equipment: equipment)
    }

    @Published private(set) var fullBody = FullBodyFraming() {
        didSet { if oldValue.confirmed && !fullBody.confirmed { positionID = UUID() } }
    }

    var timedPosition: UUID? {
        #if DEBUG && targetEnvironment(simulator)
        if CaptureReceipt.testMovie != nil && ProcessInfo.processInfo.environment["FITNESS_UI_TEST_TIMER"] == "1" {
            // One fixed camera for the lifetime of this sample workout.
            return UUID(uuidString: ProcessInfo.processInfo.environment["FITNESS_UI_TEST_ID"] ?? "")
        }
        #endif
        guard lifecycle.intent == .running, let reference = referenceForNextSet(),
              reference.body != nil || reference.equipment != nil else { return nil }
        return positionID
    }
    private var freshnessCheck: Task<Void, Never>?
    private var recordingFile: URL?
    @Published private(set) var captureClock: CaptureClock?
    private var pendingPhoto: (id: UUID, continuation: CheckedContinuation<CGImage, Error>)?
    private var saveTime: UIBackgroundTaskIdentifier = .invalid

    func open() async {
        guard !Task.isCancelled else { return }
        let request = lifecycle.open()
        guard state != .recording && state != .saving else { return }
        state = .preparing
        resetMeasurements()
        let allowed: Bool
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: allowed = true
        case .notDetermined: allowed = await AVCaptureDevice.requestAccess(for: .video)
        default: allowed = false
        }
        guard lifecycle.accepts(request), !Task.isCancelled else { return }
        guard allowed else { state = .denied; return }
        driver.open { [weak self] running, interrupted in
            guard let self, self.lifecycle.accepts(request), self.state == .preparing else { return }
            if interrupted {
                self.interrupt()
            } else if running {
                self.state = .ready
                self.startFraming()
                self.measureLevel()
                self.monitorFreshness(request)
            } else {
                self.state = .unavailable
            }
        }
    }

    func select(_ station: GymStation?, repeating reference: Reference? = nil, scan: Bool = false) {
        scanForEquipment = scan
        automaticGuide = scan ? station : nil
        displayedStation = station
        usesFullBody = station == nil
        nextSet = reference
        startFraming()
    }

    func confirmFullBody(_ value: Bool) {
        guard usesFullBody, state == .ready else { return }
        expireMeasurements()
        let now = ProcessInfo.processInfo.systemUptime
        fullBody.confirm(value && level && fullBody.fresh(now), now: now)
        if fullBody.confirmed { clearPreviewHint() }
    }

    private func startFraming(discovered: EquipmentHold? = nil) {
        positionID = UUID()
        clearPreviewHint()
        rescan = EquipmentRescan()
        let station = displayedStation
        mirroredGuide = discovered?.mirrored ?? nextSet?.equipment?.mirrored ?? false
        equipment = EquipmentHold()
        reusedEquipment = false
        outlineReady = false
        framingHint = nil
        fitPercent = 0
        let request = outline.reset()
        guard state == .ready, lifecycle.intent == .running else { return }
        fullBody = FullBodyFraming(repeating: nextSet?.body)
        // Discovery already established three consistent frames. Require
        // one fresh, matching frame on the selected guide, not another hold.
        let returning = nextSet?.equipment != nil
        equipment = discovered ?? nextSet?.equipment ?? EquipmentHold()
        nextSet = nil
        if usesFullBody {
            driver.selectFullBody(scan: scanForEquipment) { [weak self] edges, frame, time in
                guard let self, self.state == .ready, self.level else { return }
                let now = ProcessInfo.processInfo.systemUptime
                guard self.outline.accept(request, sampledAt: time, now: now) else { return }
                self.fullBody.sample(edges, at: time)
                guard self.scanForEquipment else { return }
                let hint = self.hintHold.update(frame, at: time, now: now, confirmedBody: self.fullBody.confirmed)
                if hint != self.previewHint { self.previewHint = hint }
                if let found = self.equipment.discover(
                    now - time < 0.45 ? frame : nil, at: time, confirmedBody: self.fullBody.confirmed
                ) {
                    self.automaticGuide = found
                    self.displayedStation = found
                    self.usesFullBody = false
                    self.startFraming(discovered: self.equipment)
                }
            }
            return
        }
        driver.select(station) { [weak self] frame, sampledAt in
            guard let self, let station, self.state == .ready else { return }
            let now = ProcessInfo.processInfo.systemUptime
            let first = self.outline.sampledAt == nil
            guard now - sampledAt < 0.45, self.outline.accept(request, sampledAt: sampledAt, now: now) else { return }
            let ready = self.equipment.check(frame.match, for: station, width: frame.width,
                                             height: frame.height, now: sampledAt, resumed: first && returning)
            let automatic = self.scanForEquipment
            if self.rescan.needsSearch(frame, for: station, automatic: automatic && self.level,
                                       at: sampledAt, now: now) {
                self.select(nil, scan: true)
                return
            }
            let percent = Int((frame.match.expected.coverage * 100).rounded())
            let other = frame.match.station.map { $0 != station } ?? false
            let hint = automatic && other ? "正在核对新器械…" : frame.adjustment
            if self.reusedEquipment != self.equipment.reused { self.reusedEquipment = self.equipment.reused }
            if self.framingHint != hint { self.framingHint = hint }
            if self.fitPercent != percent { self.fitPercent = percent }
            if self.outlineReady != ready { self.outlineReady = ready }
            if !other && !frame.match.ambiguous &&
                (frame.match.station != nil || frame.match.hint != nil || percent >= 55) &&
                self.mirroredGuide != frame.match.mirrored {
                self.mirroredGuide = frame.match.mirrored
            }
        }
    }

    private func measureLevel() {
        guard motion.isDeviceMotionAvailable else {
            message = "当前设备无法测量水平角，请换用支持运动传感器的 iPhone。"
            return
        }
        let request = tilt.reset()
        motion.deviceMotionUpdateInterval = 0.2
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            let sampledAt = data?.timestamp ?? ProcessInfo.processInfo.systemUptime
            let aligned = data.map {
                let g = $0.gravity
                return g.y < -0.94 && abs(g.x) <= 0.087 && abs(g.z) <= 0.174
            } ?? false
            Task { @MainActor [weak self] in
                guard let self, self.state == .ready,
                      self.tilt.accept(request, sampledAt: sampledAt, now: ProcessInfo.processInfo.systemUptime) else { return }
                if !aligned { self.rescan = EquipmentRescan() }
                if !aligned && self.usesFullBody {
                    self.fullBody = FullBodyFraming()
                    self.equipment = EquipmentHold()
                    self.clearPreviewHint()
                }
                if self.level != aligned { self.level = aligned }
            }
        }
    }

    private func monitorFreshness(_ request: UUID) {
        freshnessCheck?.cancel()
        freshnessCheck = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                guard let self, self.lifecycle.accepts(request), self.state == .ready else { return }
                self.expireMeasurements()
            }
        }
    }

    private func expireMeasurements() {
        let now = ProcessInfo.processInfo.systemUptime
        if level && !tilt.fresh(at: now) {
            level = false
            fullBody = FullBodyFraming()
        }
        if usesFullBody, !level || !outline.fresh(at: now) {
            if outline.sampledAt != nil { fullBody = FullBodyFraming() }
            equipment = EquipmentHold()
            clearPreviewHint()
        }
        if !outline.fresh(at: now) {
            rescan = EquipmentRescan()
            if outlineReady { outlineReady = false }
            if fitPercent != 0 { fitPercent = 0 }
            if framingHint != nil { framingHint = nil }
        }
    }

    private func resetMeasurements() {
        positionID = UUID()
        clearPreviewHint()
        if let id = pendingPhoto?.id { finishPhoto(id, with: .failure(CancellationError())) }
        freshnessCheck?.cancel()
        freshnessCheck = nil
        motion.stopDeviceMotionUpdates()
        tilt.reset()
        outline.reset()
        equipment = EquipmentHold()
        reusedEquipment = false
        fullBody = FullBodyFraming()
        level = false
        outlineReady = false
        framingHint = nil
        fitPercent = 0
    }

    private enum PhotoError: LocalizedError {
        case unavailable, timedOut

        var errorDescription: String? {
            switch self {
            case .unavailable: "相机还没准备好，等取景画面恢复后再拍。"
            case .timedOut: "没收到新的画面，请保持相机打开再拍一次。"
            }
        }
    }

    func trainingPhoto() async throws -> CGImage {
        try Task.checkCancellation()
        let id = UUID(), generation = previewGeneration
        let image: CGImage = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                guard !Task.isCancelled, lifecycle.accepts(generation), state == .ready, pendingPhoto == nil else {
                    continuation.resume(throwing: Task.isCancelled ? CancellationError() : PhotoError.unavailable)
                    return
                }
                pendingPhoto = (id, continuation)
                driver.trainingPhoto(id) { [weak self] frame in
                    if let frame { self?.finishPhoto(id, with: .success(frame)) }
                    else { self?.finishPhoto(id, with: .failure(PhotoError.unavailable)) }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                    self?.finishPhoto(id, with: .failure(PhotoError.timedOut))
                }
            }
        } onCancel: { [weak self] in
            Task { @MainActor in self?.finishPhoto(id, with: .failure(CancellationError())) }
        }
        try Task.checkCancellation()
        guard state == .ready, lifecycle.accepts(generation) else { throw CancellationError() }
        return image
    }

    private func finishPhoto(_ id: UUID, with result: Result<CGImage, Error>) {
        guard let request = pendingPhoto, request.id == id else { return }
        pendingPhoto = nil
        driver.cancelTrainingPhoto(id)
        request.continuation.resume(with: result)
    }

    func muteCoach() { driver.muteCoach() }

    func record(station: GymStation?, coach: () -> VoiceRecording? = { nil }, prepare: () -> URL?, save: @escaping @MainActor (URL) async -> Void) {
        guard lifecycle.intent == .running, state == .ready, pendingPhoto == nil else { return }
        expireMeasurements()
        guard station == displayedStation,
              PhoneFraming.ready(station: station, level: level, outlineReady: outlineReady, confirmed: fullBody.confirmed) else {
            message = station == nil ? "请重新调平手机，确认全身入镜。" : "请重新调平手机，让器械边缘贴合虚线。"
            return
        }
        guard let file = prepare() else { return }
        captureClock = nil
        state = .recording
        recordingFile = file
        resetMeasurements()
        // Keep the owner until the driver returns this exact reservation, even
        // if the preview has disappeared before the file can be closed.
        driver.record(to: file, coaching: coach(), began: { [weak self] clock in
            guard let self, self.state == .recording, self.recordingFile == file else { return }
            self.captureClock = clock
        }) { [self] reserved in
            guard recordingFile == reserved else { return }
            recordingFile = nil
            captureClock = nil
            state = .saving
            Task { @MainActor [self] in
                await save(reserved)
                self.endSaveTime()
                switch self.lifecycle.intent {
                case .closed: self.state = .preparing
                case .interrupted: self.state = .interrupted
                case .needsRestart: self.state = .needsRestart
                case .running:
                    self.state = .preparing
                    await self.open()
                }
            }
        }
    }

    func stop() {
        guard state == .recording || state == .saving else { return }
        if saveTime == .invalid {
            saveTime = UIApplication.shared.beginBackgroundTask(withName: "Finish training recording") { [weak self] in
                self?.endSaveTime()
            }
        }
        guard state == .recording, let file = recordingFile else { return }
        state = .saving
        captureClock = nil
        driver.stop(file: file)
    }

    func interrupt(needsRestart: Bool = false) {
        guard lifecycle.intent != .closed else { return }
        nextSet = nil
        lifecycle.interrupt(needsRestart: needsRestart)
        resetMeasurements()
        if state == .recording { stop() }
        if state != .saving { state = lifecycle.intent == .needsRestart ? .needsRestart : .interrupted }
    }

    func resumeAfterInterruption(manual: Bool = false) async {
        guard lifecycle.intent == .interrupted || (manual && lifecycle.intent == .needsRestart) else { return }
        await open()
    }

    var previewGeneration: UUID { lifecycle.generation }

    // Called synchronously after persistence, before record() decides whether
    // to reopen. A background stop or interruption invalidates this request.
    func stopForSelection(from generation: UUID) -> Bool {
        guard state == .saving, lifecycle.accepts(generation) else { return false }
        close()
        return true
    }

    func close() {
        guard lifecycle.intent != .closed else { return }
        nextSet = nil
        lifecycle.close()
        resetMeasurements()
        stop()
        driver.close()
    }

    private func endSaveTime() {
        guard saveTime != .invalid else { return }
        UIApplication.shared.endBackgroundTask(saveTime)
        saveTime = .invalid
    }
}

private final class CameraSurface: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    private var oriented = false

    func orientOnce() {
        guard !oriented, let connection = preview.connection else { return }
        if connection.isVideoRotationAngleSupported(90), connection.videoRotationAngle != 90 {
            connection.videoRotationAngle = 90
        }
        oriented = true
    }
}

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    func makeUIView(context: Context) -> UIView {
        let surface = CameraSurface()
        surface.preview.session = session
        surface.preview.videoGravity = .resizeAspect
        return surface
    }
    func updateUIView(_ view: UIView, context: Context) {
        // Level and outline updates can arrive several times per second.
        // Reconfiguring the camera connection for each UI refresh is unnecessary.
        (view as? CameraSurface)?.orientOnce()
    }
}
