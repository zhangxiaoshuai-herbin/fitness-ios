import AVFoundation
import CoreMotion
import SwiftUI
import UIKit

final class PhoneCamera: NSObject, ObservableObject, AVCaptureFileOutputRecordingDelegate {
    enum State: Equatable { case preparing, denied, unavailable, ready, recording, saving }
    @Published private(set) var state: State = .preparing
    @Published private(set) var level = false
    @Published var message: String?
    let session = AVCaptureSession()
    private let output = AVCaptureMovieFileOutput()
    private let queue = DispatchQueue(label: "fitness.camera.session")
    private let motion = CMMotionManager()
    private var active = false
    private var configured = false
    private var keepAlive: PhoneCamera?
    private var onFile: ((URL) -> Void)?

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
                        output.maxRecordedDuration = CMTime(seconds: 180, preferredTimescale: 600)
                        output.maxRecordedFileSize = 160_000_000
                        if let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(90) {
                            connection.videoRotationAngle = 90
                        }
                        configured = true
                    } else { session.removeInput(input) }
                }
                session.commitConfiguration()
            }
            if configured && !session.isRunning { session.startRunning() }
            let ready = session.isRunning
            DispatchQueue.main.async {
                guard self.active else { return }
                self.state = ready ? .ready : .unavailable
                if ready { self.measureLevel() }
            }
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

    func record(save: @escaping (URL) -> Void) {
        guard active, state == .ready, level else { return }
        state = .recording
        onFile = save
        keepAlive = self
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".mov")
        queue.async { [self] in
            guard session.isRunning, !output.isRecording else {
                DispatchQueue.main.async { self.finished(file: file, usable: false) }
                return
            }
            output.startRecording(to: file, recordingDelegate: self)
        }
    }

    func stop() {
        guard state == .recording else { return }
        state = .saving
        queue.async { self.output.stopRecording() }
    }

    func close() {
        active = false
        motion.stopDeviceMotionUpdates()
        level = false
        stop()
        queue.async { if self.session.isRunning { self.session.stopRunning() } }
    }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo file: URL,
                    from connections: [AVCaptureConnection], error: Error?) {
        let usable = error == nil || (error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool == true
        DispatchQueue.main.async { self.finished(file: file, usable: usable) }
    }

    private func finished(file: URL, usable: Bool) {
        if usable { onFile?(file) } else { message = "本次录像未能完成，请检查空间和相机后重试。" }
        try? FileManager.default.removeItem(at: file)
        onFile = nil
        keepAlive = nil
        state = .preparing
        if active {
            Task { @MainActor [weak self] in
                guard let self, self.active else { return }
                await self.open()
            }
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
