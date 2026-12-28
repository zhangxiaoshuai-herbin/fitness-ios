import AVFoundation
import CoreGraphics

/// A location is only a search filter, never an identity or permission to
/// submit an analysis. Coordinates use Vision's lower-left origin.
struct ClipSearchArea: Equatable {
    let center: CGPoint

    init?(tap: CGPoint, size: CGSize) {
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0,
              tap.x.isFinite, tap.y.isFinite, (0...size.width).contains(tap.x),
              (0...size.height).contains(tap.y) else { return nil }
        center = CGPoint(x: tap.x / size.width, y: 1 - tap.y / size.height)
    }

    var bounds: CGRect {
        CGRect(x: center.x - 0.14, y: center.y - 0.19, width: 0.28, height: 0.38)
            .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    func overlay(in size: CGSize) -> CGRect {
        let box = bounds
        return CGRect(x: box.minX * size.width, y: (1 - box.maxY) * size.height,
                      width: box.width * size.width, height: box.height * size.height)
    }

    func accepts(_ people: PoseAssociation, usable: Set<Int>) -> Bool {
        let box = bounds
        let matching = people.torsos.indices.filter { index in
            let point = people.torsos[index].center
            return point.x >= box.minX && point.x <= box.maxX && point.y >= box.minY && point.y <= box.maxY
        }
        // A second torso is ambiguous even if only one has visible joints.
        guard matching.count == 1, let index = matching.first else { return false }
        return people.isDistinct(index) && usable.contains(index)
    }
}

// Only an empty or unmatched lead-in permits an automatic look-ahead.
// Conflicting evidence must not become an invitation to find another wearer.
enum ClipPhotoDecision: Equatable {
    case keepLooking
    case chooseManually
    case suggest(Int)

    var index: Int? {
        if case .suggest(let index) = self { return index }
        return nil
    }
}

struct ClipPreviewMatch {
    let requestedTime: Double
    let frame: PoseFrame
    let usable: Set<Int>
    var photoMatch: Int? = nil
}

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

    #if DEBUG && targetEnvironment(simulator)
    private let createdAt = ProcessInfo.processInfo.systemUptime
    #endif

    nonisolated func mark(_ step: StaticString) {
        #if DEBUG && targetEnvironment(simulator)
        guard ProcessInfo.processInfo.environment["FITNESS_UI_TEST_CAPTURE_SAVE"] == "1" else { return }
        let ms = Int((ProcessInfo.processInfo.systemUptime - createdAt) * 1000)
        print("FITNESS_PICKER \(step) elapsed_ms=\(ms)")
        #endif
    }

    nonisolated func matches(url: URL, station: String) -> Bool {
        self.url == url && self.station == station
    }

    #if os(iOS)
    // A single actor owns this movie from the final decode check until the
    // picker closes. Never transfer an AVURLAsset to the main actor.
    private(set) var verifiedOriginal = false

    func verifyOriginal(at file: URL) async throws {
        guard file == url else { throw CocoaError(.fileReadInvalidFileName) }
        try await PhoneRecordingFile.requireDecodableSilentVideo(in: asset)
        verifiedOriginal = true
        mark("verified")
    }
    #endif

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
        if reader.usesLegPress { return reader.hasLegPressSetup(person, image: frame.image) }
        return reader.usesBench || reader.angle(person, side: .left, image: frame.image) != nil ||
            reader.angle(person, side: .right, image: frame.image) != nil
    }

    func usablePeople(in frame: PoseFrame) async throws -> Set<Int> {
        var valid = Set<Int>()
        for i in frame.people.indices {
            try Task.checkCancellation()
            if await canStart(frame, index: i) { valid.insert(i) }
        }
        try Task.checkCancellation()
        return valid
    }

    // Always compare *all* detections before checking joint visibility.
    // A bystander with missing joints must not silently vanish from the match.
    func matchedPerson(_ photo: TrainingAppearance, in frame: PoseFrame, usable: Set<Int>) -> Int? {
        guard !Task.isCancelled, let index = photo.match(in: frame),
              usable.contains(index), frame.association.isDistinct(index) else { return nil }
        return index
    }

    // A single-frame pose dropout can make two similar outfits look unique.
    // Decode a second still only for a plausible first match. Keep the original
    // frame and its index for the picker, regardless of detection order later.
    private static let confirmationInterval = 0.20

    // A request at +0.20s can return the sample still on screen at that
    // instant, e.g. +4/24s. Advance only on an early timestamp. Never skip
    // over a valid sample just because a person was missing or ambiguous.
    func confirmationFrame(after time: Double) async throws -> PoseFrame? {
        guard time.isFinite, time >= 0 else { return nil }
        let target = time + Self.confirmationInterval
        for offset in [0.0, 0.01, 0.03, 0.05] {
            let sample = try await decode(at: target + offset)
            guard sample.time >= target - 1.0 / 600 else { continue }
            guard FrameContinuity.check(previous: time, requested: target, actual: sample.time) == .advance
            else { return nil }
            return try await identify(sample)
        }
        return nil
    }

    func photoDecision(_ photo: TrainingAppearance, in frame: PoseFrame, usable: Set<Int>) async -> ClipPhotoDecision {
        guard let index = matchedPerson(photo, in: frame, usable: usable) else {
            return frame.people.count > 1 ? .chooseManually : .keepLooking
        }
        guard let check = try? await confirmationFrame(after: frame.time),
              !Task.isCancelled, Self.corroborates(photo, index: index, in: frame, with: check)
        else { return .chooseManually }
        return .suggest(index)
    }

    // The first frame already passed matchedPerson. A second vote must come
    // from a different sample and exactly one plausible trajectory both ways.
    static func corroborates(_ photo: TrainingAppearance, index: Int, in frame: PoseFrame,
                             with check: PoseFrame) -> Bool {
        let requested = frame.time + confirmationInterval
        guard frame.people.indices.contains(index), frame.association.isDistinct(index),
              check.time >= requested - 1.0 / 600,
              FrameContinuity.check(previous: frame.time, requested: requested, actual: check.time) == .advance,
              let other = photo.match(in: check), check.association.isDistinct(other),
              frame.image.width == check.image.width, frame.image.height == check.image.height,
              !frame.people[index].torso.changesLane(to: check.people[other].torso, width: frame.image.width,
                                                     height: frame.image.height),
              !TrainingAppearance.didReverse(frame.people[index], in: frame.image, check.people[other], in: check.image)
        else { return false }
        return frame.people[index].torso.uniqueMatch(in: check.association.torsos) == other &&
            check.people[other].torso.uniqueMatch(in: frame.association.torsos) == index
    }

    // The tripod may see an empty rack before the lifter walks in. Once
    // anyone is visible we must decide at that point, never scan past a
    // conflict or a partial repetition to find a more convenient wearer.
    func directOpening(for photo: TrainingAppearance) async throws -> ClipAnalysisSelection? {
        let length = try await duration()
        guard length >= ClipWindow.minimum, !reader.usesLegPress else { return nil }
        let last = ClipWindow().lastStart(duration: length)
        for time in [0.0] + Self.searchTimes(after: 0, through: last) {
            try Task.checkCancellation()
            let sample = try await decode(at: time)
            guard abs(sample.time - time) <= 0.10, length - sample.time >= 1 else { return nil }
            let first = try await identify(sample)
            if first.people.isEmpty { continue }
            return try await verifySetup(first, requested: time, length: length, photo: photo)
        }
        return nil
    }

    // Colour sampling can fail briefly even with a steady, extended limb.
    // Keep only the initial setup, checking every transition in both
    // directions. A measured mismatch ends the attempt, never restart it.
    private func verifySetup(_ first: PoseFrame, requested: Double, length: Double,
                             photo: TrainingAppearance) async throws -> ClipAnalysisSelection? {
        var sides = extendedSides(first)
        guard sides.left || sides.right else { return nil }
        var prior = first
        var continuity = TrainingAppearance.ClipContinuity(person: first.people[0], image: first.image)
        var firstMatch: ClipAnalysisSelection?
        for n in 0...10 {
            try Task.checkCancellation()
            let time = requested + Double(n) / 10
            let frame: PoseFrame
            if n == 0 {
                frame = first
            } else {
                guard time <= length - 1, firstMatch != nil || time <= ClipWindow().lastStart(duration: length)
                else { return nil }
                let image = try await decode(at: time)
                guard abs(image.time - time) <= 0.10,
                      FrameContinuity.check(previous: prior.time, requested: time, actual: image.time) == .advance
                else { return nil }
                frame = try await identify(image)
                let now = extendedSides(frame)
                sides = (sides.left && now.left, sides.right && now.right)
                guard sides.left || sides.right,
                      prior.people[0].torso.uniqueMatch(in: frame.association.torsos) == 0,
                      frame.people[0].torso.uniqueMatch(in: prior.association.torsos) == 0,
                      !continuity.conflicts(from: prior, selected: 0, to: frame, candidate: 0)
                else { return nil }
            }
            prior = frame
            switch photo.openingEvidence(in: frame) {
            case .conflict: return nil
            case .unclear: continue
            case .match: break
            }
            if let firstMatch {
                guard frame.time - firstMatch.frameTime >= Self.confirmationInterval - 1.0 / 600 else { continue }
                guard firstMatch.torso.uniqueMatch(in: frame.association.torsos) == 0,
                      !firstMatch.torso.changesLane(to: frame.people[0].torso, width: frame.image.width,
                                                    height: frame.image.height) else { return nil }
                return firstMatch
            }
            firstMatch = ClipAnalysisSelection(requestedTime: time, frameTime: frame.time,
                                               torso: frame.people[0].torso, checkedSetup: true)
            if n == 0 {
                guard let second = try await confirmationFrame(after: frame.time) else { return nil }
                let b = extendedSides(second)
                guard (sides.left && b.left) || (sides.right && b.right),
                      Self.corroborates(photo, index: 0, in: frame, with: second) else { return nil }
                return firstMatch
            }
        }
        return nil
    }

    // A suggested person alone is insufficient. Both frames must show a
    // single person at rest, with the same visible side extended.
    private func extendedSides(_ frame: PoseFrame) -> (left: Bool, right: Bool) {
        guard frame.people.count == 1, frame.association.isDistinct(0) else { return (false, false) }
        let person = frame.people[0]
        func extended(_ side: PoseSide) -> Bool {
            (reader.angle(person, side: side, image: frame.image)?.angle ?? 0) >= 150
        }
        return (extended(.left), extended(.right))
    }

    // A manually marked area is a search hint only. It never selects someone.
    func nextStart(after start: Double, through last: Double,
                   area: ClipSearchArea? = nil, photo: TrainingAppearance? = nil) async throws -> ClipPreviewMatch? {
        guard area == nil || photo == nil else { return nil }
        for time in Self.searchTimes(after: start, through: last) {
            try Task.checkCancellation()
            let frame: PoseFrame
            do {
                frame = try await reader.frame(time)
            } catch let error as AVError where error.code == .noImageAtTime {
                continue
            }
            let usable = try await usablePeople(in: frame)
            if let area, !area.accepts(frame.association, usable: usable) { continue }
            try Task.checkCancellation()
            var match: Int?
            if let photo {
                let decision = await photoDecision(photo, in: frame, usable: usable)
                try Task.checkCancellation()
                if decision == .keepLooking { continue }
                match = decision.index
            }
            guard !usable.isEmpty else {
                if photo != nil { return nil }
                continue
            }
            return ClipPreviewMatch(requestedTime: time, frame: frame, usable: usable, photoMatch: match)
        }
        try Task.checkCancellation()
        return nil
    }

    static func searchTimes(after start: Double, through last: Double) -> [Double] {
        guard start.isFinite, last.isFinite, start >= 0, last > start else { return [] }
        var times: [Double] = []
        // Search at the slider's resolution first. Jumping straight to one
        // second can miss the entire setup before the first repetition.
        for offset in [0.25, 0.5, 0.75, 1.0, 2, 3, 4, 5, 6, 7, 8] {
            let time = min(last, start + offset)
            guard time > (times.last ?? start) else { continue }
            times.append(time)
            if time == last { break }
        }
        return times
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
