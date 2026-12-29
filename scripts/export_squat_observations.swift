// Build with App/SimulatorPoseSample.swift. This exporter reads only the
// pinned public-domain movie, never an app library or a user-supplied path.
import AVFoundation
import CryptoKit
import Vision

@main
struct ExportSquatObservations {
    enum ExportError: Error { case unexpectedFrame(Int, [Double]) }

    static func main() async throws {
        let movie = URL(fileURLWithPath: "Tests/Fixtures/squat-observed.mp4")
        let digest = SHA256.hash(data: try Data(contentsOf: movie)).map { String(format: "%02x", $0) }.joined()
        guard digest == SimulatorPoseSample.movieHash else { throw CocoaError(.fileReadCorruptFile) }
        // The MP4 starts with a 41 ms empty edit. Seek just inside each
        // presentation time with the same generator settings as ClipPoseReader.
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: movie))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 720, height: 720)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.08, preferredTimescale: 600)
        var frames = [SimulatorPoseSample.Frame]()
        for index in 0..<239 {
            let expected = 0.041 + Double(index) / 24
            // Asking just *before* a frame may return its predecessor, even
            // with a zero before-tolerance: the earlier frame is still on screen.
            var observations = [Double]()
            var selected: (CGImage, Double)?
            for delta in [0.004, 0, 0.018, -0.002] {
                let requested = CMTime(seconds: expected + delta, preferredTimescale: 60000)
                guard let decoded = try? await generator.image(at: requested) else { continue }
                let actual = decoded.actualTime.seconds
                observations.append(actual)
                if decoded.image.width == 720, decoded.image.height == 406, abs(actual - expected) < 0.002 {
                    selected = (decoded.image, actual)
                    break
                }
            }
            guard let (image, actual) = selected else { throw ExportError.unexpectedFrame(index, observations) }
            let frame = try autoreleasepool { () throws -> SimulatorPoseSample.Frame in
                let request = VNDetectHumanBodyPoseRequest()
                try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
                let bodies = try (request.results ?? []).map { person -> [[Double]] in
                    let points = try person.recognizedPoints(.all)
                    return SimulatorPoseSample.names.map { name -> [Double] in
                        guard let point = points[name] else { return [0, 0, 0] }
                        return [Double(point.location.x), Double(point.location.y), Double(point.confidence)]
                    }
                }
                return SimulatorPoseSample.Frame(time: actual, bodies: bodies)
            }
            frames.append(frame)
            if index % 40 == 0 { NSLog("Frame %d at %.6f", index, actual) }
        }
        let observed = frames.filter { !$0.bodies.isEmpty }.count
        guard observed > frames.count / 2 else { throw CocoaError(.coderInvalidValue) }
        let sample = SimulatorPoseSample(sha256: digest, revision: VNDetectHumanBodyPoseRequest.defaultRevision, frames: frames)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(sample).write(to: URL(fileURLWithPath: "squat-vision.json"), options: .atomic)
        print("Vision revision \(sample.revision) found bodies in \(observed) of \(frames.count) frames")
    }
}
