import AVFoundation
import Foundation

// All session mutations, output commands and recording state live on queue.
// The UI may only attach the stable session to its preview and observe notifications.
// AVFoundation delegate calls re-enter queue with the file URL, never AV objects.
final class CameraSessionDriver: NSObject, @unchecked Sendable, AVCaptureFileOutputRecordingDelegate {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "fitness.camera.session")
    private let movie = AVCaptureMovieFileOutput()
    private let frames = AVCaptureVideoDataOutput()
    private let sampler = AlignmentSampler()
    private var configured = false
    private var recording = CameraRecordingGate()
    private var completion: (@MainActor @Sendable (URL) -> Void)?
    private var closing = false
    private var reopen: (@MainActor @Sendable (Bool, Bool) -> Void)?

    func open(ready: @escaping @MainActor @Sendable (_ running: Bool, _ interrupted: Bool) -> Void) {
        queue.async { [self] in
            // A page may reappear while the old movie is still being finalized.
            if closing { reopen = ready }
            else { startSession(ready) }
        }
    }

    private func startSession(_ ready: @escaping @MainActor @Sendable (Bool, Bool) -> Void) {
        dispatchPrecondition(condition: .onQueue(queue))
        if !configured { configure() }
        if configured && !session.isRunning { session.startRunning() }
        let running = session.isRunning
        let interrupted = session.isInterrupted
        DispatchQueue.main.async { ready(running, interrupted) }
    }

    private func configure() {
        dispatchPrecondition(condition: .onQueue(queue))
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device) else { return }
        session.beginConfiguration()
        defer {
            if !configured {
                if session.outputs.contains(frames) { session.removeOutput(frames) }
                if session.outputs.contains(movie) { session.removeOutput(movie) }
                if session.inputs.contains(input) { session.removeInput(input) }
            }
            session.commitConfiguration()
        }
        if session.canSetSessionPreset(.hd1280x720) { session.sessionPreset = .hd1280x720 }
        guard session.canAddInput(input) else { return }
        session.addInput(input)
        guard session.canAddOutput(movie) else { return }
        session.addOutput(movie)
        movie.movieFragmentInterval = CMTime(seconds: 1, preferredTimescale: 600)
        movie.maxRecordedDuration = CMTime(seconds: 180, preferredTimescale: 600)
        movie.maxRecordedFileSize = 160_000_000
        if let connection = movie.connection(with: .video), connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
        }
        frames.alwaysDiscardsLateVideoFrames = true
        frames.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        ]
        guard session.canAddOutput(frames) else { return }
        session.addOutput(frames)
        guard let connection = frames.connection(with: .video),
              connection.isVideoRotationAngleSupported(90) else { return }
        connection.videoRotationAngle = 90
        frames.setSampleBufferDelegate(sampler, queue: sampler.queue)
        configured = true
    }

    func select(_ station: GymStation?,
                report: @escaping @MainActor @Sendable (_ ready: Bool, _ percent: Int, _ sampledAt: Double) -> Void) {
        guard let station else { sampler.pause(); return }
        sampler.select(station, report: report)
    }

    func record(to file: URL, finish: @escaping @MainActor @Sendable (URL) -> Void) {
        sampler.pause()
        queue.async { [self] in
            guard recording.begin(file) else {
                // Don't release an in-flight reservation on a duplicate start.
                if recording.file?.standardizedFileURL != file.standardizedFileURL {
                    DispatchQueue.main.async { finish(file) }
                }
                return
            }
            completion = finish
            guard !closing, session.isRunning, !session.isInterrupted, !movie.isRecording else {
                // No AVFoundation callback will arrive for a recording we never started.
                finishRecording(file)
                return
            }
            movie.startRecording(to: file, recordingDelegate: self)
        }
    }

    func stop(file: URL) {
        queue.async { [self] in
            if recording.requestStop(file) { movie.stopRecording() }
        }
    }

    func close() {
        sampler.pause()
        queue.async { [self] in
            reopen = nil
            if let file = recording.file {
                // stopRunning must not preempt didStart or the final file callback.
                closing = true
                if recording.requestStop(file) { movie.stopRecording() }
            } else if session.isRunning {
                session.stopRunning()
            }
        }
    }

    func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo file: URL,
                    from connections: [AVCaptureConnection]) {
        queue.async { [self] in
            if recording.didStart(file) { movie.stopRecording() }
        }
    }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo file: URL,
                    from connections: [AVCaptureConnection], error: Error?) {
        // An interrupted movie may still contain playable fragments. Hand it to
        // the store for validation even if AVFoundation reported a recording error.
        queue.async { [self] in finishRecording(file) }
    }

    private func finishRecording(_ file: URL) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard let original = recording.takeFinished(file), let finish = completion else { return }
        completion = nil
        DispatchQueue.main.async { finish(original) }
        guard closing else { return }
        closing = false
        if session.isRunning { session.stopRunning() }
        if let ready = reopen {
            reopen = nil
            startSession(ready)
        }
    }
}

// Selection, counters and the report callback are confined to this delegate's
// serial queue. Pixel buffers and their locked storage never leave the callback.
private final class AlignmentSampler: NSObject, @unchecked Sendable, AVCaptureVideoDataOutputSampleBufferDelegate {
    let queue = DispatchQueue(label: "fitness.camera.alignment")
    private var station: GymStation = .rack
    private var previousSample = -1.0
    private var alignedSamples = 0
    private var report: (@MainActor @Sendable (Bool, Int, Double) -> Void)?

    func select(_ station: GymStation, report: @escaping @MainActor @Sendable (Bool, Int, Double) -> Void) {
        queue.async { [self] in
            self.station = station
            self.report = report
            previousSample = -1
            alignedSamples = 0
        }
    }

    func pause() {
        queue.async { [self] in report = nil }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        dispatchPrecondition(condition: .onQueue(queue))
        let sampledAt = ProcessInfo.processInfo.systemUptime
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        guard let report, time.isFinite, time - previousSample >= 0.25 || time < previousSample,
              let buffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              CVPixelBufferGetPlaneCount(buffer) >= 1 else { return }
        if time - previousSample > 0.65 || time < previousSample { alignedSamples = 0 }
        previousSample = time
        guard CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let address = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) else { return }
        let height = CVPixelBufferGetHeightOfPlane(buffer, 0)
        let stride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        let luma = UnsafeBufferPointer(start: address.assumingMemoryBound(to: UInt8.self), count: height * stride)
        let score = OutlineFit.measure(lines: station.outline, luma: luma,
                                       width: CVPixelBufferGetWidthOfPlane(buffer, 0), height: height, stride: stride)
        alignedSamples = score.accepted ? min(alignedSamples + 1, 3) : 0
        let ready = alignedSamples == 3
        let percent = Int((score.coverage * 100).rounded())
        DispatchQueue.main.async { report(ready, percent, sampledAt) }
    }
}
