import AVFoundation
import CoreGraphics

/// Resolve both views before replacing either one. Never project joint coordinates
/// onto a different frame just because the original frame couldn't be decoded.
actor RepFrameReader {
    struct Still {
        let image: CGImage
        let time: Double
        let bend: BendFrame?
    }

    struct Pair {
        let first: Still
        let second: Still
    }

    enum Position: Equatable {
        case progress(Double)
        case bends
    }

    private var asset: AVURLAsset?

    func read(_ comparison: RepComparison, from url: URL, at position: Position) async throws -> Pair {
        try Task.checkCancellation()
        guard url.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
        if asset?.url != url { asset = AVURLAsset(url: url) }
        guard let asset else { throw CocoaError(.fileReadUnknown) }
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, comparison.second.cycle.end <= duration else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let first = try await still(comparison.first, asset: asset, at: position)
        let second = try await still(comparison.second, asset: asset, at: position)
        try Task.checkCancellation()
        return Pair(first: first, second: second)
    }

    private func still(_ entry: RepComparison.Entry, asset: AVURLAsset, at position: Position) async throws -> Still {
        try Task.checkCancellation()
        switch position {
        case .bends:
            guard let frame = entry.frame, let image = try await frame.still(from: asset.url) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            return Still(image: image, time: frame.time, bend: frame)
        case .progress(let fraction):
            guard fraction.isFinite, (0...1).contains(fraction) else { throw CocoaError(.fileReadCorruptFile) }
            let target = entry.time(at: fraction)
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 800, height: 800)
            generator.requestedTimeToleranceBefore = .zero
            generator.requestedTimeToleranceAfter = .zero
            // A presentation timestamp may precede the requested seek by one frame.
            // At a boundary, retry a little inside the interval. Keep the real PTS.
            let offset = min(0.05, entry.duration / 2)
            let inward = min(entry.cycle.end - offset, max(entry.cycle.start + offset, target))
            for time in target == inward ? [target] : [target, inward] {
                try Task.checkCancellation()
                let seek = CMTime(seconds: time, preferredTimescale: 6000)
                guard let sample = try? await generator.image(at: seek) else { continue }
                let pts = sample.actualTime.seconds
                guard (entry.cycle.start...entry.cycle.end).contains(pts), abs(pts - target) <= 0.09 else { continue }
                return Still(image: sample.image, time: pts, bend: nil)
            }
            throw CocoaError(.fileReadCorruptFile)
        }
    }
}
