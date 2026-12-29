#if os(macOS) || (DEBUG && targetEnvironment(simulator))
import Foundation
import Vision

/// Raw, unordered Vision observations. No selection, clothing, tracking, counts or coach decisions.
struct SimulatorPoseSample: Codable {
    static let movieHash = "a44fa1dd699a6d7fae9967580e5cd152b8d6725623f22236c6a6b343b87b102e"
    static let names: [VNHumanBodyPoseObservation.JointName] = [
        .leftShoulder, .rightShoulder, .leftHip, .rightHip, .leftKnee, .rightKnee, .leftAnkle, .rightAnkle,
        .leftElbow, .rightElbow, .leftWrist, .rightWrist, .nose, .neck, .root
    ]
    struct Frame: Codable {
        let time: Double
        // Each body contains (x, y, confidence) triples in the order above.
        let bodies: [[[Double]]]
    }
    let sha256: String
    let revision: Int
    let frames: [Frame]
}
#endif

#if DEBUG && targetEnvironment(simulator)
import CryptoKit

extension SimulatorPoseSample {
    private static let bundled: SimulatorPoseSample? = {
        guard let url = Bundle.main.url(forResource: "squat-vision", withExtension: "json"),
              let bytes = try? Data(contentsOf: url),
              let sample = try? JSONDecoder().decode(Self.self, from: bytes),
              sample.sha256 == movieHash, sample.frames.count == 239 else { return nil }
        return sample
    }()

    // Only the dedicated UI-test session may use the exported observations.
    // A different movie, even under the same name, always goes to native Vision.
    static func forUITest(movie: URL?) -> Self? {
        let env = ProcessInfo.processInfo.environment
        guard env["FITNESS_UI_TEST_PHOTO"] == "1", env["FITNESS_UI_TEST_CAPTURE_SAVE"] == "1",
              let token = env["FITNESS_UI_TEST_ID"], let id = UUID(uuidString: token),
              let movie, movie.isFileURL,
              movie == Bundle.main.url(forResource: "squat-observed", withExtension: "mp4") ||
              Array(movie.deletingLastPathComponent().pathComponents.suffix(3)) == ["FitnessUITests", id.uuidString, "Clips"],
              let bytes = try? Data(contentsOf: movie, options: .mappedIfSafe),
              SHA256.hash(data: bytes).map({ String(format: "%02x", $0) }).joined() == movieHash
        else { return nil }
        return bundled
    }

    func observations(at time: Double, width: Int, height: Int) throws
    -> [[VNHumanBodyPoseObservation.JointName: PosePerson.Joint]] {
        guard width == 720, height == 406, time.isFinite, (0..<10).contains(time) else {
            throw CocoaError(.coderInvalidValue)
        }
        guard let offset = frames.first?.time, (0...0.05).contains(offset) else { throw CocoaError(.coderInvalidValue) }
        let index = Int(((time - offset) * 24).rounded())
        guard frames.indices.contains(index), abs(frames[index].time - time) <= 0.002 else {
            throw CocoaError(.coderInvalidValue)
        }
        return try frames[index].bodies.map { body in
            guard body.count == Self.names.count else { throw CocoaError(.coderInvalidValue) }
            var joints: [VNHumanBodyPoseObservation.JointName: PosePerson.Joint] = [:]
            for (name, point) in zip(Self.names, body) {
                guard point.count == 3, point.allSatisfy({ $0.isFinite }) else { throw CocoaError(.coderInvalidValue) }
                joints[name] = .init(location: CGPoint(x: point[0], y: point[1]), confidence: Float(point[2]))
            }
            return joints
        }
    }
}
#endif
