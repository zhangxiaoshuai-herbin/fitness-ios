import AVFoundation
import CoreImage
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
    private var pendingCoach: VoiceRecording?
    private var pendingStart: (@MainActor @Sendable (CaptureClock) -> Void)?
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
        session.automaticallyConfiguresApplicationAudioSession = false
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
        movie.maxRecordedDuration = CMTime(seconds: Double(CaptureClock.limit), preferredTimescale: 600)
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
                report: @escaping @MainActor @Sendable (EquipmentFrame, Double) -> Void) {
        guard let station, let clock = session.synchronizationClock else { sampler.pause(); return }
        sampler.select(station, after: CMClockGetTime(clock), clock: clock, report: report)
    }

    func selectFullBody(scan: Bool, report: @escaping @MainActor @Sendable (TripodEdges?, EquipmentFrame?, Double) -> Void) {
        guard let clock = session.synchronizationClock else { sampler.pause(); return }
        sampler.selectFullBody(after: CMClockGetTime(clock), clock: clock, scan: scan, report: report)
    }

    func trainingPhoto(_ id: UUID, finish: @escaping @MainActor @Sendable (CGImage?) -> Void) {
        queue.async { [self] in
            guard !closing, recording.file == nil, session.isRunning, !session.isInterrupted,
                  let clock = session.synchronizationClock else {
                DispatchQueue.main.async { finish(nil) }
                return
            }
            // Video output timestamps use this clock. A callback arriving after
            // the countdown may still carry an earlier frame from the pipeline.
            sampler.requestPhoto(id, after: CMClockGetTime(clock), finish: finish)
        }
    }

    func cancelTrainingPhoto(_ id: UUID) {
        // Serialize with registration, even when cancellation is immediate.
        queue.async { [self] in sampler.cancelPhoto(id) }
    }

    func muteCoach() {
        queue.async { [self] in
            pendingCoach = nil
            sampler.stopCoaching()
        }
    }

    func record(to file: URL, coaching: VoiceRecording?,
                began: @escaping @MainActor @Sendable (CaptureClock) -> Void,
                finish: @escaping @MainActor @Sendable (URL) -> Void) {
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
            pendingStart = began
            pendingCoach = coaching
            movie.startRecording(to: file, recordingDelegate: self)
        }
    }

    func stop(file: URL) {
        queue.async { [self] in
            guard recording.file?.standardizedFileURL == file.standardizedFileURL else { return }
            pendingCoach = nil
            sampler.stopCoaching()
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
        let start = CaptureClock(startedAt: ProcessInfo.processInfo.systemUptime)
        queue.async { [self] in
            guard recording.file?.standardizedFileURL == file.standardizedFileURL else { return }
            if recording.didStart(file) { movie.stopRecording(); return }
            if let began = pendingStart, !closing {
                pendingStart = nil
                DispatchQueue.main.async { began(start) }
            }
            guard let coaching = pendingCoach, !closing else { return }
            pendingCoach = nil
            guard let clock = session.synchronizationClock else {
                DispatchQueue.main.async { coaching.send(coaching.id, .lost, 0) }
                return
            }
            sampler.startCoaching(coaching, after: CMClockGetTime(clock))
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
        pendingStart = nil
        pendingCoach = nil
        sampler.stopCoaching()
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
    private var fullBody: (after: CMTime, clock: CMClock, scan: Bool,
                           report: @MainActor @Sendable (TripodEdges?, EquipmentFrame?, Double) -> Void)?
    private var equipmentTime = EquipmentFrameTime(after: .infinity)
    private var equipmentClock: CMClock?
    private var report: (@MainActor @Sendable (EquipmentFrame, Double) -> Void)?
    private lazy var photoContext = CIContext(options: [.cacheIntermediates: false])
    private var photo: (id: UUID, after: CMTime, finish: @MainActor @Sendable (CGImage?) -> Void)?

    func requestPhoto(_ id: UUID, after: CMTime,
                      finish: @escaping @MainActor @Sendable (CGImage?) -> Void) {
        queue.async { [self] in
            guard photo == nil, after.isNumeric else {
                DispatchQueue.main.async { finish(nil) }
                return
            }
            photo = (id, after, finish)
        }
    }

    func cancelPhoto(_ id: UUID) {
        queue.async { [self] in
            if photo?.id == id { photo = nil }
        }
    }

    private func deliverPhoto(_ sample: CMSampleBuffer, at timestamp: CMTime) {
        guard let request = photo, timestamp.isNumeric, timestamp > request.after,
              CMSampleBufferDataIsReady(sample),
              let buffer = CMSampleBufferGetImageBuffer(sample) else { return }
        photo = nil
        // AVCaptureVideoDataOutput already rotates pixels by 90 degrees. Render
        // eagerly, without retaining the pool buffer or rotating a second time.
        let image: CGImage? = autoreleasepool {
            guard CVPixelBufferGetHeight(buffer) > CVPixelBufferGetWidth(buffer) else { return nil }
            let input = CIImage(cvPixelBuffer: buffer)
            return photoContext.createCGImage(input, from: input.extent, format: .RGBA8,
                                              colorSpace: CGColorSpaceCreateDeviceRGB(), deferred: false)
        }
        DispatchQueue.main.async { request.finish(image) }
    }

    func selectFullBody(after: CMTime, clock: CMClock, scan: Bool,
                        report: @escaping @MainActor @Sendable (TripodEdges?, EquipmentFrame?, Double) -> Void) {
        queue.async { [self] in
            equipmentClock = nil
            self.report = nil
            fullBody = (after, clock, scan, report)
            previousSample = -1
        }
    }

    func select(_ station: GymStation, after: CMTime, clock: CMClock,
                report: @escaping @MainActor @Sendable (EquipmentFrame, Double) -> Void) {
        queue.async { [self] in
            equipmentTime = EquipmentFrameTime(after: after.seconds)
            equipmentClock = clock
            fullBody = nil
            self.station = station
            self.report = report
            previousSample = -1
        }
    }

    private var voice: VoiceRecording?
    private var tracker: LiveRepCoach?
    private var origin = 0.0
    private var uptime = 0.0
    private var sampled = -1.0

    func startCoaching(_ recording: VoiceRecording, after: CMTime) {
        let now = ProcessInfo.processInfo.systemUptime
        queue.async { [self] in
            guard after.isNumeric else {
                DispatchQueue.main.async { recording.send(recording.id, .lost, now) }
                return
            }
            voice = recording
            tracker = LiveRepCoach(reference: recording.photo.appearance, station: recording.station)
            origin = after.seconds
            uptime = now
            sampled = -1
        }
    }

    func stopCoaching() {
        queue.async { [self] in voice = nil; tracker = nil }
    }

    func pause() {
        queue.async { [self] in
            equipmentClock = nil
            fullBody = nil; report = nil; voice = nil; tracker = nil
        }
    }

    private func observe(_ sample: CMSampleBuffer, at time: Double, recording: VoiceRecording) {
        guard time >= origin, tracker?.shouldSample(at: time, after: sampled) == true else { return }
        sampled = time
        let acquired = uptime + (time - origin)
        let event: LiveCoachEvent? = autoreleasepool {
            guard ProcessInfo.processInfo.systemUptime - acquired <= 0.35,
                  CMSampleBufferDataIsReady(sample),
                  let buffer = CMSampleBufferGetImageBuffer(sample) else { return .lost }
            let raw = CIImage(cvPixelBuffer: buffer)
            let scale = min(1, 720 / max(raw.extent.width, raw.extent.height))
            let input = raw.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            guard let image = photoContext.createCGImage(input, from: input.extent.integral, format: .RGBA8,
                                                         colorSpace: CGColorSpaceCreateDeviceRGB(), deferred: false),
                  let pose = try? ClipPoseReader.trainingPortrait(image) else { return .lost }
            return tracker?.consume(PoseFrame(image: image, people: pose.people, time: time))
        }
        guard let event else { return }
        if event == .lost { voice = nil; tracker = nil }
        DispatchQueue.main.async { recording.send(recording.id, event, acquired) }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        dispatchPrecondition(condition: .onQueue(queue))
        let sampledAt = ProcessInfo.processInfo.systemUptime
        let timestamp = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        if photo != nil { deliverPhoto(sampleBuffer, at: timestamp) }
        let time = timestamp.seconds
        if let voice { observe(sampleBuffer, at: time, recording: voice); return }
        guard report != nil || fullBody != nil, time.isFinite, time - previousSample >= 0.25 || time < previousSample,
              let buffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              CVPixelBufferGetPlaneCount(buffer) >= 1 else { return }
        // A delayed frame left behind the review screen cannot consume the
        // first sample slot or unlock the next recording.
        let acquired: Double
        if let equipmentClock {
            guard let fresh = equipmentTime.captureTime(frame: time,
                clock: CMClockGetTime(equipmentClock).seconds, uptime: sampledAt) else { return }
            acquired = fresh
        } else {
            guard fullBody != nil else { return }
            acquired = sampledAt
        }
        previousSample = time
        guard CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let address = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) else { return }
        let height = CVPixelBufferGetHeightOfPlane(buffer, 0)
        let stride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        let luma = UnsafeBufferPointer(start: address.assumingMemoryBound(to: UInt8.self), count: height * stride)
        let width = CVPixelBufferGetWidthOfPlane(buffer, 0)
        if let fullBody {
            guard fullBody.after.isNumeric, timestamp > fullBody.after else { return }
            let age = CMTimeSubtract(CMClockGetTime(fullBody.clock), timestamp).seconds
            guard age.isFinite, age >= 0, age < 1 else { return }
            let edges = TripodEdges(luma: luma, width: width, height: height, stride: stride)
            let frame: EquipmentFrame?
            if fullBody.scan && age < 0.45 {
                let match = EquipmentMatch.detect(expected: nil, luma: luma, width: width, height: height, stride: stride)
                frame = EquipmentFrame(match: match, width: width, height: height, adjustment: nil)
            } else { frame = nil }
            let deliver = fullBody.report
            DispatchQueue.main.async { deliver(edges, frame, sampledAt - age) }
            return
        }
        guard let report else { return }
        let match = EquipmentMatch.detect(expected: station, luma: luma, width: width, height: height, stride: stride)
        let adjustment: String?
        if match.ambiguous {
            adjustment = "画面里有多种轮廓，请只对准要用的器械。"
        } else if let other = match.station, other != station {
            adjustment = "画面更像\(other.equipmentName)，请对准\(station.equipmentName)。"
        } else if let hint = match.hint {
            adjustment = hint.text
        } else if let edge = match.missingEdge, match.expected.coverage >= 0.55 {
            adjustment = "\(edge)没对上。移开遮挡，让它贴着虚线。"
        } else {
            adjustment = match.expected.adjustment(lines: station.lines(mirrored: match.mirrored), luma: luma,
                width: width, height: height, stride: stride)
        }
        let frame = EquipmentFrame(match: match, width: width, height: height, adjustment: adjustment)
        DispatchQueue.main.async { report(frame, acquired) }
    }
}
