import AVFoundation
import CoreGraphics

/// One preview request per reader. Publish the still before attempting Vision so
/// an unavailable pose model cannot prevent selecting or reviewing a clip range.
actor ClipPreviewReader {
    private let url: URL
    private let station: String
    private lazy var asset = AVURLAsset(url: url)
    private lazy var reader = ClipPoseReader(asset: asset, station: station)

    init(url: URL, station: String) {
        self.url = url
        self.station = station
    }

    func duration() async throws -> Double {
        try Task.checkCancellation()
        let length = try await asset.load(.duration).seconds
        try Task.checkCancellation()
        guard length.isFinite, length > 0.25 else { throw CocoaError(.fileReadCorruptFile) }
        return length
    }

    func decode(at seconds: Double) async throws -> PoseFrame {
        try Task.checkCancellation()
        guard seconds.isFinite, seconds >= 0 else { throw CocoaError(.fileReadCorruptFile) }
        let time = CMTime(seconds: seconds, preferredTimescale: 600)
        let sample = try await reader.generator.image(at: time)
        try Task.checkCancellation()
        guard sample.actualTime.seconds.isFinite else { throw CocoaError(.fileReadCorruptFile) }
        return PoseFrame(image: sample.image, people: [], time: sample.actualTime.seconds)
    }

    func identify(_ source: PoseFrame) async throws -> PoseFrame {
        try Task.checkCancellation()
        let result = try reader.detectPose(image: source.image, time: source.time)
        try Task.checkCancellation()
        return result
    }

    func canStart(_ frame: PoseFrame, index: Int) async -> Bool {
        guard !Task.isCancelled, frame.people.indices.contains(index),
              frame.association.isDistinct(index) else { return false }
        let person = frame.people[index]
        return reader.usesBench || reader.angle(person, side: .left, image: frame.image) != nil ||
            reader.angle(person, side: .right, image: frame.image) != nil
    }

    // Static functions are not isolated to an actor instance. Hop to a separate
    // actor before even creating the asset, independent of in-flight pose work.
    static func endImage(url: URL, cutoff: Double) async throws -> CGImage {
        try await EndPreview().image(url: url, cutoff: cutoff)
    }

    private actor EndPreview {
        func image(url: URL, cutoff: Double) async throws -> CGImage {
            try Task.checkCancellation()
            guard cutoff.isFinite, cutoff >= 0.01 else { throw CocoaError(.fileReadCorruptFile) }
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 720, height: 720)
            generator.requestedTimeToleranceBefore = CMTime(seconds: 0.15, preferredTimescale: 600)
            generator.requestedTimeToleranceAfter = .zero
            let sample = try await generator.image(at: CMTime(seconds: cutoff - 0.01, preferredTimescale: 600))
            try Task.checkCancellation()
            return sample.image
        }
    }
}
