// Build with App/SimulatorPoseSample.swift. This exporter reads only the
// pinned public-domain movie, never an app library or a user-supplied path.
import AVFoundation
import CoreImage
import CryptoKit
import Vision

@main
struct ExportSquatObservations {
    static func main() async throws {
        let movie = URL(fileURLWithPath: "Tests/Fixtures/squat-observed.mp4")
        let digest = SHA256.hash(data: try Data(contentsOf: movie)).map { String(format: "%02x", $0) }.joined()
        guard digest == SimulatorPoseSample.movieHash else { throw CocoaError(.fileReadCorruptFile) }
        // This MP4 opens with an empty 41 ms edit. Read the track in order
        // and preserve its presentation timestamps, including that first gap.
        let asset = AVURLAsset(url: movie)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        guard let track = tracks.first else { throw CocoaError(.fileReadCorruptFile) }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        guard reader.canAdd(output) else { throw CocoaError(.fileReadCorruptFile) }
        reader.add(output)
        guard reader.startReading() else { throw CocoaError(.fileReadCorruptFile) }
        defer { reader.cancelReading() }
        let context = CIContext(options: [.cacheIntermediates: false])
        var frames = [SimulatorPoseSample.Frame]()
        while let buffer = output.copyNextSampleBuffer() {
            let frame = try autoreleasepool { () throws -> SimulatorPoseSample.Frame in
                let time = CMSampleBufferGetPresentationTimeStamp(buffer)
                guard let pixels = CMSampleBufferGetImageBuffer(buffer) else { throw CocoaError(.coderInvalidValue) }
                let source = CIImage(cvPixelBuffer: pixels)
                guard let image = context.createCGImage(source, from: source.extent),
                      image.width == 720, image.height == 406 else { throw CocoaError(.coderInvalidValue) }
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
            frames.append(frame)
        }
        guard reader.status == .completed, frames.count == 239 else { throw CocoaError(.fileReadCorruptFile) }
        print("First frame at \(frames[0].time), last at \(frames[238].time)")
        let observed = frames.filter { !$0.bodies.isEmpty }.count
        guard observed > frames.count / 2 else { throw CocoaError(.coderInvalidValue) }
        let sample = SimulatorPoseSample(sha256: digest, revision: VNDetectHumanBodyPoseRequest.defaultRevision, frames: frames)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(sample).write(to: URL(fileURLWithPath: "squat-vision.json"), options: .atomic)
        print("Vision revision \(sample.revision) found bodies in \(observed) of \(frames.count) frames")
    }
}
