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
