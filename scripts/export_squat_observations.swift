// Build with App/SimulatorPoseSample.swift. This exporter reads only the
// pinned public-domain movie, never an app library or a user-supplied path.
import AVFoundation
import CryptoKit
import Vision

@main
struct ExportSquatObservations {
    static func main() throws {
        let movie = URL(fileURLWithPath: "Tests/Fixtures/squat-observed.mp4")
        let digest = SHA256.hash(data: try Data(contentsOf: movie)).map { String(format: "%02x", $0) }.joined()
        guard digest == SimulatorPoseSample.movieHash else { throw CocoaError(.fileReadCorruptFile) }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: movie))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 720, height: 720)
        let tolerance = CMTime(value: 1, timescale: 100)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance
        let frames = try (0..<239).map { index -> SimulatorPoseSample.Frame in
            try autoreleasepool {
                let requested = CMTime(value: Int64(index), timescale: 24)
                var time = CMTime.invalid
                let image = try generator.copyCGImage(at: requested, actualTime: &time)
                guard image.width == 720, image.height == 406, abs(time.seconds - requested.seconds) <= 0.01
                else { throw CocoaError(.coderInvalidValue) }
                let request = VNDetectHumanBodyPoseRequest()
                try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
                let bodies = try (request.results ?? []).map { person -> [[Double]] in
                    let points = try person.recognizedPoints(.all)
                    return SimulatorPoseSample.names.map { name -> [Double] in
                        guard let point = points[name] else { return [0, 0, 0] }
                        return [Double(point.location.x), Double(point.location.y), Double(point.confidence)]
                    }
                }
                return SimulatorPoseSample.Frame(time: time.seconds, bodies: bodies)
            }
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
