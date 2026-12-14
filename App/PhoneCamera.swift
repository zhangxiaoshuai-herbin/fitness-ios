import AVFoundation
import CoreMotion
import SwiftUI
import UIKit

final class PhoneCamera: NSObject, ObservableObject, AVCaptureFileOutputRecordingDelegate, AVCaptureVideoDataOutputSampleBufferDelegate {
    enum State: Equatable { case preparing, denied, unavailable, interrupted, needsRestart, ready, recording, saving }
    @Published private(set) var state: State = .preparing
    @Published private(set) var level = false
    @Published private(set) var outlineReady = false
    @Published private(set) var fitPercent = 0
    @Published var message: String?
    let session = AVCaptureSession()
    private let output = AVCaptureMovieFileOutput()
    private let frames = AVCaptureVideoDataOutput()
    private let queue = DispatchQueue(label: "fitness.camera.session")
    private let frameQueue = DispatchQueue(label: "fitness.camera.alignment")
    private var sampleStation: GymStation = .rack
    private var displayedStation: GymStation = .rack
    private var previousSample = -1.0
    private var alignedSamples = 0
    private var lastFitUpdate = 0.0
    private let motion = CMMotionManager()
    private var active = false
    private var configured = false
    private var keepAlive: PhoneCamera?
    private var saveTime: UIBackgroundTaskIdentifier = .invalid
    private var onFile: (@MainActor (URL) async -> Void)?

    @MainActor func open() async {
        active = true
        guard state != .recording && state != .saving else { return }
        state = .preparing
        let allowed = AVCaptureDevice.authorizationStatus(for: .video) == .authorized ||
            AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined
        guard allowed else { state = .denied; return }
        if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            guard active, !Task.isCancelled else { return }
            guard granted else { state = .denied; return }
        }
        queue.async { [self] in
            if !configured {
                session.beginConfiguration()
                if session.canSetSessionPreset(.hd1280x720) { session.sessionPreset = .hd1280x720 }
                if let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                   let input = try? AVCaptureDeviceInput(device: device),
                   session.canAddInput(input) {
                    session.addInput(input)
                    if session.canAddOutput(output) {
                        session.addOutput(output)
                        output.movieFragmentInterval = CMTime(seconds: 1, preferredTimescale: 600)
                        output.maxRecordedDuration = CMTime(seconds: 180, preferredTimescale: 600)
                        output.maxRecordedFileSize = 160_000_000
                        if let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(90) {
                            connection.videoRotationAngle = 90
                        }
                        frames.alwaysDiscardsLateVideoFrames = true
                        frames.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
                        if session.canAddOutput(frames) {
                            session.addOutput(frames)
                            frames.setSampleBufferDelegate(self, queue: frameQueue)
                            if let connection = frames.connection(with: .video), connection.isVideoRotationAngleSupported(90) {
                                connection.videoRotationAngle = 90
                                configured = true
                            }
                        }
                        if !configured {
                            if session.outputs.contains(frames) { session.removeOutput(frames) }
                            session.removeOutput(output)
                            session.removeInput(input)
                        }
                    } else { session.removeInput(input) }
                }
                session.commitConfiguration()
            }
            if configured && !session.isRunning { session.startRunning() }
            let ready = session.isRunning
            let interrupted = session.isInterrupted
            DispatchQueue.main.async {
                guard self.active else { return }
                guard self.state == .preparing else { return }
                self.state = interrupted ? .interrupted : (ready ? .ready : .unavailable)
                if self.state == .ready { self.measureLevel() }
            }
        }
    }

    func select(_ station: GymStation) {
        displayedStation = station
        outlineReady = false; fitPercent = 0; lastFitUpdate = 0
        frameQueue.async {
            self.sampleStation = station
            self.alignedSamples = 0
            self.previousSample = -1
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        guard time.isFinite, time-previousSample >= 0.25 || time < previousSample,
              let buffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              CVPixelBufferGetPlaneCount(buffer) >= 1 else { return }
        if time-previousSample > 0.65 || time < previousSample { alignedSamples = 0 }
        previousSample = time
        guard CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let address = CVPixelBufferGetBaseAddressOfPlane(buffer,0) else { return }
        let height = CVPixelBufferGetHeightOfPlane(buffer,0), stride = CVPixelBufferGetBytesPerRowOfPlane(buffer,0)
        let station = sampleStation
        let score = OutlineFit.measure(lines: station.outline,
                                       luma: UnsafeBufferPointer(start: address.assumingMemoryBound(to: UInt8.self), count: height*stride),
                                       width: CVPixelBufferGetWidthOfPlane(buffer,0), height: height, stride: stride)
        alignedSamples = score.accepted ? min(alignedSamples+1,3) : 0
        let ready = alignedSamples == 3, percent = Int((score.coverage*100).rounded())
        DispatchQueue.main.async {
            guard self.active, self.state == .ready, self.displayedStation == station else { return }
            self.lastFitUpdate = ProcessInfo.processInfo.systemUptime
            if self.fitPercent != percent { self.fitPercent = percent }
            if self.outlineReady != ready { self.outlineReady = ready }
        }
    }

    private func measureLevel() {
        guard motion.isDeviceMotionAvailable else {
            message = "当前设备无法测量水平角，请换用支持运动传感器的 iPhone。"
            return
        }
        motion.deviceMotionUpdateInterval = 0.2
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let self else { return }
            guard let gravity = data?.gravity else { self.level = false; return }
            // Require portrait, a level horizon and a near-horizontal optical axis.
            let aligned = gravity.y < -0.94 && abs(gravity.x) <= 0.087 && abs(gravity.z) <= 0.174
            if self.level != aligned { self.level = aligned }
        }
    }

    @MainActor func record(prepare: () -> URL?, save: @escaping @MainActor (URL) async -> Void) {
        guard active, state == .ready, level else { return }
        guard outlineReady, ProcessInfo.processInfo.systemUptime-lastFitUpdate < 1 else {
            message = "器械轮廓还未稳定，请按虚线重新对齐。"; return
        }
        guard let file = prepare() else { return }
        state = .recording
        onFile = save
        keepAlive = self
        queue.async { [self] in
            guard session.isRunning, !output.isRecording else {
                Task { @MainActor in await self.finished(file: file) }
                return
            }
            output.startRecording(to: file, recordingDelegate: self)
        }
    }

    @MainActor func stop() {
        guard state == .recording || state == .saving else { return }
        if saveTime == .invalid {
            saveTime = UIApplication.shared.beginBackgroundTask(withName: "Finish training recording") { [weak self] in
                self?.endSaveTime()
            }
        }
        guard state == .recording else { return }
        state = .saving
        queue.async { if self.output.isRecording { self.output.stopRecording() } }
    }

    @MainActor func interrupt(needsRestart: Bool = false) {
        guard active else { return }
        motion.stopDeviceMotionUpdates()
        level = false
        select(displayedStation)
        if state == .recording { stop() }
        if state != .saving { state = needsRestart ? .needsRestart : .interrupted }
    }

    @MainActor func resumeAfterInterruption() async {
        guard active, state == .interrupted || state == .needsRestart else { return }
        await open()
    }

    @MainActor func close() {
        active = false
        motion.stopDeviceMotionUpdates()
        level = false
        select(displayedStation)
        stop()
        queue.async { if self.session.isRunning { self.session.stopRunning() } }
    }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo file: URL,
                    from connections: [AVCaptureConnection], error: Error?) {
        Task { @MainActor in await self.finished(file: file) }
    }

    func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, from connections: [AVCaptureConnection]) {
        DispatchQueue.main.async {
            if !self.active || self.state == .saving {
                self.queue.async { if self.output.isRecording { self.output.stopRecording() } }
            }
        }
    }

    @MainActor private func endSaveTime() {
        guard saveTime != .invalid else { return }
        UIApplication.shared.endBackgroundTask(saveTime)
        saveTime = .invalid
    }

    @MainActor private func finished(file: URL) async {
        guard let save = onFile else { return }
        state = .saving
        onFile = nil
        await save(file)
        endSaveTime()
        keepAlive = nil
        select(displayedStation)
        state = .preparing
        if active {
            await open()
        }
    }
}

private final class CameraSurface: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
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
        if let connection = (view as? CameraSurface)?.preview.connection, connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
        }
    }
}
