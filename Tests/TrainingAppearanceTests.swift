import AVFoundation
import CoreGraphics
import Vision
import XCTest
#if os(iOS)
@testable import Fitness
#endif

final class TrainingAppearanceTests: XCTestCase {
    private typealias RGB = (Int, Int, Int)
    private let blue = (36, 94, 192), red = (185, 53, 43), black = (32, 34, 40)

    private func person(_ points: [CGPoint], knees: Bool = true) -> PosePerson {
        let names: [VNHumanBodyPoseObservation.JointName] = [.leftShoulder, .rightShoulder, .leftHip,
                                                            .rightHip, .leftKnee, .rightKnee]
        let joints = Dictionary(uniqueKeysWithValues: zip(names, points).enumerated().map { i, pair in
            (pair.0, PosePerson.Joint(location: pair.1, confidence: !knees && i >= 4 ? 0.2 : 0.95))
        })
        let xs = points.prefix(4).map(\.x), ys = points.prefix(4).map(\.y)
        let box = CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
        let span = max(box.width, box.height)
        return PosePerson(joints: joints, torso: TorsoLocation(center: CGPoint(x: box.midX, y: box.midY), span: span),
                          box: box.insetBy(dx: -0.15 * span, dy: -0.15 * span))
    }

    private func scene(_ outfits: [(CGFloat, RGB, RGB)], lying: Bool = false,
                       knees: Bool = true, head: RGB = (75, 85, 95), longShirt: Bool = false,
                       rightShorts: RGB? = nil) throws -> PoseFrame {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(data: nil, width: 320, height: 320, bitsPerComponent: 8,
                                               bytesPerRow: 0, space: space,
                                               bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.scaleBy(x: 320, y: 320)
        let rotation = lying ? CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 1, ty: 0) : .identity
        var people: [PosePerson] = []
        for (x, shirt, shorts) in outfits {
            func paint(_ color: RGB, _ y: CGFloat, _ height: CGFloat) {
                context.setFillColor(red: CGFloat(color.0) / 255, green: CGFloat(color.1) / 255,
                                     blue: CGFloat(color.2) / 255, alpha: 1)
                context.fill(CGRect(x: x - 0.09, y: y, width: 0.18, height: height).applying(rotation))
            }
            paint(head, 0.8, 0.15)
            paint(shirt, 0.48, 0.32)
            paint(shorts, 0.23, 0.25)
            if let rightShorts {
                context.setFillColor(red: CGFloat(rightShorts.0) / 255, green: CGFloat(rightShorts.1) / 255,
                                     blue: CGFloat(rightShorts.2) / 255, alpha: 1)
                context.fill(CGRect(x: x, y: 0.23, width: 0.09, height: 0.25).applying(rotation))
            }
            if longShirt { paint(shirt, 0.413, 0.067) }
            let points = [CGPoint(x: x - 0.05, y: 0.76), CGPoint(x: x + 0.05, y: 0.76),
                          CGPoint(x: x - 0.04, y: 0.48), CGPoint(x: x + 0.04, y: 0.48),
                          CGPoint(x: x - 0.04, y: 0.25), CGPoint(x: x + 0.04, y: 0.25)]
            people.append(person(points.map { $0.applying(rotation) }, knees: knees))
        }
        return PoseFrame(image: try XCTUnwrap(context.makeImage()), people: people, time: 0)
    }

    func testShirtOverWaistDoesNotHideShortsOrPromoteAnIdenticalOutfit() throws {
        let photo = try scene([(0.5, blue, black)], longShirt: true)
        let reference = try XCTUnwrap(TrainingAppearance(frame: photo, person: 0))
        XCTAssertEqual(reference.match(in: try scene([(0.5, blue, black)])), 0)
        XCTAssertNil(reference.match(in: try scene([(0.5, blue, red)], longShirt: true)))
        XCTAssertNil(reference.match(in: try scene([(0.25, blue, black), (0.75, blue, black)], longShirt: true)))
        XCTAssertNil(TrainingAppearance(frame: try scene([(0.5, blue, blue)], longShirt: true), person: 0))
    }

    func testPhotoCueIgnoresHeadAndFollowsClothingAcrossPositionAndRotation() throws {
        let standing = try scene([(0.5, blue, black)])
        let cue = try XCTUnwrap(TrainingAppearance(frame: standing, person: 0))
        XCTAssertEqual(MemoryLayout<TrainingAppearance>.size, 6)
        let changedHead = try scene([(0.3, blue, black)], head: red)
        XCTAssertEqual(TrainingAppearance(frame: changedHead, person: 0), cue)
        let later = try scene([(0.25, red, black), (0.75, (51, 109, 207), (46, 48, 54))], lying: true)
        XCTAssertEqual(cue.match(in: later), 1)
        let reordered = PoseFrame(image: later.image, people: Array(later.people.reversed()), time: 1)
        XCTAssertEqual(cue.match(in: reordered), 0)
    }

    func testDirectSetupRejectsVisibleConflictsEvenWithIncompleteSamples() throws {
        let ref = try scene([(0.5, blue, black)])
        let cue = try XCTUnwrap(TrainingAppearance(frame: ref, person: 0))
        XCTAssertEqual(cue.openingEvidence(in: ref), .match)
        XCTAssertEqual(cue.openingEvidence(in: try scene([(0.5, blue, black)], knees: false)), .unclear)
        XCTAssertEqual(cue.openingEvidence(in: try scene([(0.5, red, black)], knees: false)), .conflict)
        XCTAssertEqual(cue.openingEvidence(in: try scene([(0.5, blue, red)])), .conflict)
        XCTAssertEqual(cue.openingEvidence(in: try scene([(0.5, blue, blue)])), .conflict)
        XCTAssertEqual(cue.openingEvidence(in: try scene([(0.25, blue, black), (0.75, red, black)])), .conflict)
        XCTAssertEqual(cue.openingEvidence(in: try scene([])), .conflict)
    }

    func testAloneIsNotEnoughWhenOneGarmentChangesOrLandmarksAreMissing() throws {
        let ref = try scene([(0.5, blue, black)])
        let cue = try XCTUnwrap(TrainingAppearance(frame: ref, person: 0))
        XCTAssertNil(TrainingAppearance(frame: ref, person: -1))
        XCTAssertNil(cue.match(in: try scene([(0.5, red, black)])))
        XCTAssertNil(cue.match(in: try scene([(0.5, blue, red)])))
        XCTAssertNil(cue.match(in: try scene([(0.5, blue, black)], knees: false)))
        XCTAssertNil(cue.match(in: try scene([])))
        let blank = try scene([(0.5, blue, blue)])
        XCTAssertNil(TrainingAppearance(frame: blank, person: 0))
        let dim = try scene([(0.5, (36, 40, 42), (8, 4, 2))])
        XCTAssertNil(TrainingAppearance(frame: dim, person: 0))
    }

    func testSimilarOutfitsCrowdingAndUnknownBystandersCannotPromoteOneWearer() throws {
        let cue = try XCTUnwrap(TrainingAppearance(frame: scene([(0.5, blue, black)]), person: 0))
        let duplicate = try scene([(0.25, blue, black), (0.75, blue, black)])
        XCTAssertNil(cue.match(in: duplicate))
        XCTAssertNil(TrainingAppearance(frame: duplicate, person: 0))
        // The second shirt is just beyond the acceptance threshold. A strict
        // cutoff that discarded this runner-up would promote the first wearer.
        XCTAssertNil(cue.match(in: try scene([(0.25, blue, black), (0.75, (66, 94, 192), black)])))
        XCTAssertNil(cue.match(in: try scene([(0.4, blue, black), (0.60, red, black)])))
        XCTAssertNil(cue.match(in: try scene([(0.25, blue, black), (0.75, black, black)])))
    }

    private func movie(_ name: String) throws -> AVURLAsset {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: "mp4"))
        return AVURLAsset(url: url)
    }

    // Use real decoded pixels and fixed landmarks to cover sampling even on
    // simulators that cannot run Vision. Coordinates are measured from top left.
    private func clip(_ name: String, at seconds: Double, points: [(Double, Double)],
                      offsets: [Double] = [0]) async throws -> PoseFrame {
        let generator = AVAssetImageGenerator(asset: try movie(name))
        generator.requestedTimeToleranceBefore = .zero
        // Some fixtures start after movie time zero. Ask for the first
        // actual sample, just as the production preview does.
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.08, preferredTimescale: 600)
        let sample = try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600))
        XCTAssertEqual(sample.actualTime.seconds, seconds, accuracy: 0.081, name)
        let image = sample.image
        let people = offsets.map { shift in
            person(points.map { CGPoint(x: ($0.0 + shift) / Double(image.width), y: 1 - $0.1 / Double(image.height)) })
        }
        return PoseFrame(image: image, people: people, time: sample.actualTime.seconds)
    }

    func testRecordedSquatMatchesLaterSetupButNotTwoWearersOrAnotherLifter() async throws {
        let start: [(Double, Double)] = [(394,92), (450,92), (420,203), (449,201), (409,292), (446,282)]
        let photo = try await clip("squat-observed", at: 0, points: start)
        let cue = try XCTUnwrap(TrainingAppearance(frame: photo, person: 0))
        let later = try await clip("squat-observed", at: 3.5,
                                   points: [(403,92), (451,91), (424,201), (452,200), (414,291), (447,279)])
        XCTAssertEqual(cue.match(in: later), 0)
        let duplicate = try await clip("squat-two-lanes", at: 0, points: start, offsets: [-236, 124])
        XCTAssertNil(cue.match(in: duplicate))
        let other = try await clip("pushup-observed", at: 2,
                                   points: [(145,178), (162,163), (233,185), (241,171), (303,188), (306,185)])
        XCTAssertNil(cue.match(in: other))
    }

    func testSameLegPressOutfitAcrossDifferentCameraAngles() async throws {
        let angled = try await clip("legpress-oblique", at: 0,
                                    points: [(210,225), (246,249), (327,302), (360,321), (348,189), (364,183)])
        let side = try await clip("legpress-observed", at: 2,
                                  points: [(203,170), (200,202), (273,264), (288,287), (281,163), (291,172)])
        let cue = try XCTUnwrap(TrainingAppearance(frame: angled, person: 0))
        XCTAssertEqual(cue.match(in: side), 0)
    }

    func testTrackingChecksTheSelectedShirtEvenWhenKneesAndContrastAreMissing() throws {
        let dark = try scene([(0.5, black, black)], knees: false)
        XCTAssertNil(TrainingAppearance(frame: dark, person: 0))
        var check = TrainingAppearance.ClipContinuity(person: dark.people[0], image: dark.image)
        let changedLight = try scene([(0.51, (54, 56, 62), black)], knees: false, head: red)
        XCTAssertFalse(check.conflicts(from: dark, selected: 0, to: changedLight, candidate: 0))
        let substitute = try scene([(0.51, blue, black)], knees: false)
        let tracked = changedLight.people[0].box
        XCTAssertEqual(changedLight.association.successor(of: 0, in: substitute.association, tracked: tracked), 0)
        XCTAssertTrue(check.conflicts(from: changedLight, selected: 0, to: substitute, candidate: 0))
        let bright = try scene([(0.51, (225, 225, 225), black)])
        XCTAssertTrue(check.conflicts(from: changedLight, selected: 0, to: bright, candidate: 0))
        // The next manually selected segment starts with a clean reference.
        var resumed = TrainingAppearance.ClipContinuity(person: substitute.people[0], image: substitute.image)
        XCTAssertFalse(resumed.conflicts(from: substitute, selected: 0, to: substitute, candidate: 0))
    }

    func testTrackingRejectsAChangedPairOfShortsInTheSameShirtAndBox() throws {
        for lying in [false, true] {
            let first = try scene([(0.5, blue, black)], lying: lying)
            let next = try scene([(0.5, blue, red)], lying: lying)
            let seed = first.people[0]
            XCTAssertEqual(first.association.successor(of: 0, in: next.association, tracked: seed.box), 0)
            var check = TrainingAppearance.ClipContinuity(person: seed, image: first.image)
            XCTAssertTrue(check.conflicts(from: first, selected: 0, to: next, candidate: 0))
            var fresh = TrainingAppearance.ClipContinuity(person: next.people[0], image: next.image)
            XCTAssertFalse(fresh.conflicts(from: next, selected: 0, to: next, candidate: 0))
        }
    }

    func testTrackingIgnoresHiddenOrDisagreeingLegsWithoutLearningALaterOutfit() throws {
        let first = try scene([(0.5, blue, black)])
        let changed = try scene([(0.5, blue, red)])
        let subject = changed.people[0]
        func partial(overlapping: Bool) -> PoseFrame {
            var joints = subject.joints
            if overlapping {
                joints[.rightHip] = joints[.leftHip]
                joints[.rightKnee] = joints[.leftKnee]
            } else {
                joints.removeValue(forKey: .rightKnee)
            }
            let person = PosePerson(joints: joints, torso: subject.torso, box: subject.box)
            return PoseFrame(image: changed.image, people: [person], time: 0.1)
        }
        let ambiguous = [partial(overlapping: false), partial(overlapping: true),
                         try scene([(0.5, blue, red)], rightShorts: black),
                         try scene([(0.5, blue, blue)])]
        for unclear in ambiguous {
            var check = TrainingAppearance.ClipContinuity(person: first.people[0], image: first.image)
            XCTAssertFalse(check.conflicts(from: first, selected: 0, to: unclear, candidate: 0))
            XCTAssertTrue(check.conflicts(from: unclear, selected: 0, to: changed, candidate: 0))
            var unknown = TrainingAppearance.ClipContinuity(person: unclear.people[0], image: unclear.image)
            XCTAssertFalse(unknown.conflicts(from: unclear, selected: 0, to: first, candidate: 0))
            XCTAssertFalse(unknown.conflicts(from: first, selected: 0, to: changed, candidate: 0))
        }
    }

    func testTrackingAllowsADeepShadowAndBrightnessChangesAcrossBothThighs() throws {
        let first = try scene([(0.5, blue, red)])
        var check = TrainingAppearance.ClipContinuity(person: first.people[0], image: first.image)
        for shorts: RGB in [(92, 26, 21), (235, 103, 93), (8, 2, 2)] {
            let second = try scene([(0.5, blue, shorts)])
            XCTAssertFalse(check.conflicts(from: first, selected: 0, to: second, candidate: 0))
        }
    }

    private func profile(_ shirt: RGB, _ shorts: RGB, leftNear: Bool = true,
                         overlapping: Bool = false, hem: Bool = false,
                         nearConfidence: Float = 0.95, farConfidence: Float = 0.45) throws -> PoseFrame {
        let frame = try scene([(0.5, shirt, shorts)], longShirt: hem)
        let subject = frame.people[0]
        var joints = subject.joints
        typealias Name = VNHumanBodyPoseObservation.JointName
        let pairs: [(Name, Name)] = [(.leftHip, .rightHip), (.leftKnee, .rightKnee)]
        for (left, right) in pairs {
            let near = leftNear ? left : right, far = leftNear ? right : left
            let a = try XCTUnwrap(subject.joints[near]), b = try XCTUnwrap(subject.joints[far])
            joints[near] = .init(location: a.location, confidence: nearConfidence)
            joints[far] = .init(location: overlapping ? a.location : b.location, confidence: farConfidence)
        }
        let person = PosePerson(joints: joints, torso: subject.torso, box: subject.box)
        return PoseFrame(image: frame.image, people: [person], time: 0)
    }

    func testProfileShortsRequireTwoClearStripsOnTheSameNearSide() throws {
        // Red to yellow changes the combined tint while each individual
        // normalized channel shifts by less than 0.48.
        let yellow: RGB = (214, 181, 27)
        for left in [true, false] {
            let first = try profile(red, red, leftNear: left)
            XCTAssertNil(TrainingAppearance(frame: first, person: 0))
            var check = TrainingAppearance.ClipContinuity(person: first.people[0], image: first.image)
            let changed = try profile(red, yellow, leftNear: left)
            let projected = try profile(red, yellow, leftNear: left, overlapping: true, farConfidence: 0.70)
            let uncertain = [
                try profile(red, yellow, leftNear: !left),
                try profile(red, yellow, leftNear: left, nearConfidence: 0.80),
                try profile(red, yellow, leftNear: left, overlapping: true, farConfidence: 0.83),
                try profile(red, yellow, leftNear: left, hem: true),
                try profile(red, (85, 25, 21), leftNear: left)
            ]
            for frame in uncertain {
                XCTAssertFalse(check.conflicts(from: first, selected: 0, to: frame, candidate: 0))
            }
            XCTAssertTrue(check.conflicts(from: first, selected: 0, to: changed, candidate: 0))
            XCTAssertTrue(check.conflicts(from: first, selected: 0, to: projected, candidate: 0))
        }
    }

    func testProfileShortsMustDifferFromBothShirts() throws {
        let orange: RGB = (190, 75, 33), yellow: RGB = (214, 181, 27)
        for (a, b) in [(red, orange), (orange, red)] {
            let first = try profile(a, blue)
            let changed = try profile(b, yellow)
            var check = TrainingAppearance.ClipContinuity(person: first.people[0], image: first.image)
            XCTAssertFalse(check.conflicts(from: first, selected: 0, to: changed, candidate: 0))
        }
    }

    func testTrackingRejectsAReversedTorsoInTheSameBoxAndSameOutfit() throws {
        let first = try scene([(0.5, blue, black)], lying: true)
        let original = first.people[0]
        var swapped = original.joints
        swapped[.leftShoulder] = original.joints[.leftHip]
        swapped[.rightShoulder] = original.joints[.rightHip]
        swapped[.leftHip] = original.joints[.leftShoulder]
        swapped[.rightHip] = original.joints[.rightShoulder]
        let other = PosePerson(joints: swapped, torso: original.torso, box: original.box)
        let next = PoseFrame(image: first.image, people: [other], time: 0.21)
        XCTAssertEqual(first.association.successor(of: 0, in: next.association, tracked: original.box), 0)
        XCTAssertTrue(TrainingAppearance.didReverse(original, in: first.image, other, in: next.image))
        var check = TrainingAppearance.ClipContinuity(person: original, image: first.image)
        XCTAssertTrue(check.conflicts(from: first, selected: 0, to: next, candidate: 0))
    }

    func testNearbyBystanderMissingForOneSampleCannotInheritTheTrack() throws {
        let base = try scene([(0.40, blue, black), (0.56, blue, black)])
        let alone = try scene([(0.41, blue, black)])
        let closer = try scene([(0.47, blue, black)])
        XCTAssertEqual(alone.association.successor(of: 0, in: closer.association, tracked: closer.people[0].box), 0)
        for selected in [0, 1] {
            let first = PoseFrame(image: base.image, people: selected == 0 ? base.people : Array(base.people.reversed()), time: 0)
            XCTAssertEqual(first.association.successor(of: selected, in: alone.association, tracked: alone.people[0].box), 0)
            var check = TrainingAppearance.ClipContinuity(person: first.people[selected], image: first.image)
            XCTAssertFalse(check.conflicts(from: first, selected: selected, to: alone, candidate: 0))
            var steady = check
            XCTAssertTrue(check.conflicts(from: alone, selected: 0, to: closer, candidate: 0))
            XCTAssertFalse(steady.conflicts(from: alone, selected: 0, to: alone, candidate: 0))
            XCTAssertFalse(steady.conflicts(from: alone, selected: 0, to: closer, candidate: 0))
        }
    }

    func testTrackingKeepsTheSeedColorAcrossSlowDriftAndReorderedSubjects() throws {
        let seed = try scene([(0.25, blue, black), (0.75, red, black)])
        let lifted = try scene([(0.26, (86, 144, 242), black), (0.74, red, black)])
        let flipped = PoseFrame(image: lifted.image, people: Array(lifted.people.reversed()), time: 0.125)
        var check = TrainingAppearance.ClipContinuity(person: seed.people[0], image: seed.image)
        XCTAssertFalse(check.conflicts(from: seed, selected: 0, to: flipped, candidate: 1))
        let changed = try scene([(0.25, (131, 189, 255), black), (0.75, red, black)])
        XCTAssertTrue(check.conflicts(from: flipped, selected: 1, to: changed, candidate: 0))
    }

    func testHorizontalShiftBlocksBothPreselectionAndOngoingTracking() throws {
        let first = try scene([(0.50, blue, black)])
        let ref = try XCTUnwrap(TrainingAppearance(frame: first, person: 0))
        for x in [0.42, 0.58] {
            let moved = try scene([(x, blue, black)])
            let second = PoseFrame(image: moved.image, people: moved.people, time: 0.21)
            XCTAssertEqual(ref.match(in: second), 0)
            XCTAssertEqual(first.association.successor(of: 0, in: second.association,
                                                       tracked: second.people[0].box), 0)
            XCTAssertFalse(ClipPreviewReader.corroborates(ref, index: 0, in: first, with: second))
            var identity = TrainingAppearance.ClipContinuity(person: first.people[0], image: first.image)
            XCTAssertTrue(identity.conflicts(from: first, selected: 0, to: second, candidate: 0))
            // A manual restart at the new location is independent.
            var fresh = TrainingAppearance.ClipContinuity(person: second.people[0], image: second.image)
            XCTAssertFalse(fresh.conflicts(from: second, selected: 0, to: second, candidate: 0))
        }
    }

    func testLateralVetoDoesNotPruneAnAmbiguousNeighbourOrRejectVerticalMotion() {
        func torso(_ x: Double, _ y: Double) -> TorsoLocation {
            TorsoLocation(center: CGPoint(x: x, y: y), span: 0.28)
        }
        let origin = torso(0.5, 0.6), lower = torso(0.51, 0.5), side = torso(0.585, 0.6)
        XCTAssertFalse(origin.changesLane(to: lower, width: 720, height: 406))
        XCTAssertTrue(origin.changesLane(to: side, width: 720, height: 406))
        XCTAssertEqual(origin.uniqueMatch(in: [lower]), 0)
        XCTAssertNil(origin.uniqueMatch(in: [lower, side]))
        XCTAssertTrue(origin.changesLane(to: torso(0.60, 0.6), width: 406, height: 720))
        XCTAssertTrue(origin.changesLane(to: lower, width: 0, height: 720))
    }

    func testOnlyAnUnmatchedLeadInPermitsAutomaticLookAhead() async throws {
        let setup = try scene([(0.5, blue, black)])
        let photo = try XCTUnwrap(TrainingAppearance(frame: setup, person: 0))
        let reader = ClipPreviewReader(url: try movie("squat-observed").url, station: GymStation.rack.rawValue)
        let empty = await reader.photoDecision(photo, in: try scene([]), usable: [])
        XCTAssertEqual(empty, .keepLooking)
        let different = await reader.photoDecision(photo, in: try scene([(0.5, red, black)]), usable: [0])
        XCTAssertEqual(different, .keepLooking)
        let pair = try scene([(0.25, blue, black), (0.75, blue, black)])
        let ambiguous = await reader.photoDecision(photo, in: pair, usable: [0, 1])
        XCTAssertEqual(ambiguous, .chooseManually)
        // No second sample can corroborate a plausible candidate at the end.
        let tail = PoseFrame(image: setup.image, people: setup.people, time: 60)
        let missing = await reader.photoDecision(photo, in: tail, usable: [0])
        XCTAssertEqual(missing, .chooseManually)
        XCTAssertNil(missing.index)
    }

    func testPhotoConfirmationRejectsRepeatedFramesDropoutsAndChangesOfWearer() throws {
        let first = try scene([(0.25, blue, black), (0.75, red, black)])
        let photo = try XCTUnwrap(TrainingAppearance(frame: first, person: 0))
        func confirms(_ frame: PoseFrame, time: Double = 0.21) -> Bool {
            let check = PoseFrame(image: frame.image, people: frame.people, time: time)
            return ClipPreviewReader.corroborates(photo, index: 0, in: first, with: check)
        }
        let reordered = try scene([(0.76, red, black), (0.26, blue, black)])
        XCTAssertTrue(confirms(reordered))
        XCTAssertFalse(confirms(reordered, time: 0))
        XCTAssertFalse(confirms(reordered, time: 0.08))
        XCTAssertFalse(confirms(reordered, time: 4.0 / 24))
        XCTAssertTrue(confirms(reordered, time: 5.0 / 24))
        XCTAssertFalse(confirms(reordered, time: 0.27))
        XCTAssertFalse(confirms(reordered, time: 0.55))
        XCTAssertFalse(confirms(try scene([])))
        XCTAssertFalse(confirms(try scene([(0.25, red, black)])))
        XCTAssertFalse(confirms(try scene([(0.75, blue, black)])))
        XCTAssertFalse(confirms(try scene([(0.25, blue, black), (0.75, blue, black)])))
    }

    func testTwoLanesRejectAnApparentSingleWearerWhenTheOtherPoseReturns() async throws {
        let setup: [(Double, Double)] = [(394,92), (450,92), (420,203), (449,201), (409,292), (446,282)]
        // The same shirt appears twice. Simulate a single missed detection,
        // leaving the decoded pixels intact and bringing both skeletons back.
        let missed = try await clip("squat-two-lanes", at: 0, points: setup, offsets: [-236])
        let photo = try XCTUnwrap(TrainingAppearance(frame: missed, person: 0))
        XCTAssertEqual(photo.match(in: missed), 0)
        let both = try await clip("squat-two-lanes", at: 5.0 / 24, points: setup, offsets: [-236, 124])
        XCTAssertFalse(ClipPreviewReader.corroborates(photo, index: 0, in: missed, with: both))
    }

    #if os(macOS)
    func testTimedShutterChecksRecordedFramesWithNativeVision() async throws {
        let single = ClipPreviewReader(url: try movie("squat-observed").url, station: GymStation.rack.rawValue)
        let pair = ClipPreviewReader(url: try movie("squat-two-lanes").url, station: GymStation.rack.rawValue)
        let first = try await single.decode(at: 0)
        let still = try ClipPoseReader.trainingPortrait(first.image)
        let photo = try XCTUnwrap(TrainingAppearance(frame: still, person: 0))
        let person = try XCTUnwrap(still.people.first)
        let reader = TripodReader()
        let scope = TripodShutter.Scope(workout: UUID(), photo: UUID(), framing: UUID(), movement: "杠铃背蹲")
        // Exercise real Vision and fixed source timestamps. This does not
        // measure iPhone capture latency or substitute for the gym trial.
        for twoLanes in [false, true] {
            var gate = TripodShutter(scope: scope, anchor: person.box, tapped: 0)
            var previous = -1.0
            var decisions = [TripodShutter.Decision]()
            for t in [0.08, 0.20, 0.33] {
                let frame = try await (twoLanes ? pair : single).decode(at: t)
                XCTAssertGreaterThan(frame.time, previous)
                previous = frame.time
                let observation: TripodShutter.Observation
                do {
                    observation = try await reader.read(frame.image, matching: photo)
                } catch is ClipSelectionLost {
                    observation = .ambiguous
                }
                decisions.append(gate.observe(observation, current: scope,
                    requested: 5 + frame.time, now: 5.06 + frame.time))
            }
            if twoLanes {
                XCTAssertFalse(decisions.contains(.start))
                XCTAssertTrue(decisions.contains(.cancel))
            } else {
                XCTAssertEqual(decisions, [.wait, .wait, .start])
            }
        }
    }

    func testFirstVisionFrameMatchesTheStandingLifterWithoutSkippingTheOpening() async throws {
        let movie = try self.movie("squat-observed")
        let reader = ClipPoseReader(asset: movie, station: GymStation.rack.rawValue)
        let first = try await reader.frame(0)
        let reference = try XCTUnwrap(TrainingAppearance(frame: first, person: 0))
        let preview = ClipPreviewReader(url: movie.url, station: GymStation.rack.rawValue)
        let result = try await preview.directOpening(for: reference)
        let selected = try XCTUnwrap(result)
        XCTAssertEqual(selected.requestedTime, 0)
        XCTAssertEqual(selected.frameTime, first.time, accuracy: 0.002)
    }

    func testDirectOpeningUsesRealMovieAndDeclinesTwoLanes() async throws {
        let station = GymStation.rack.rawValue
        let asset = try movie("squat-observed")
        let reader = ClipPoseReader(asset: asset, station: station)
        let still = try await reader.frame(3.5)
        let photo = try XCTUnwrap(TrainingAppearance(frame: still, person: 0))
        let pair = ClipPreviewReader(url: try movie("squat-two-lanes").url, station: station)
        let rejected = try await pair.directOpening(for: photo)
        XCTAssertNil(rejected)
        let single = ClipPreviewReader(url: asset.url, station: station)
        let selected = try await single.directOpening(for: photo)
        if selected == nil {
            // Public test movie only. Do not log images, clothing or body coordinates.
            let initial = try await reader.frame(0)
            let origin = TrainingAppearance(frame: initial, person: 0)
            func describe(_ frame: PoseFrame) -> String {
                let angles = frame.people.map { person in
                    [PoseSide.left, .right].map { side in
                        Int(reader.angle(person, side: side, image: frame.image)?.angle ?? 0)
                    }
                }
                return "evidence=\(photo.openingEvidence(in: frame)) time=\(frame.time) bodies=\(frame.people.count) angles=\(angles) photo=\(photo.match(in: frame) ?? -1) initial=\(origin?.match(in: frame) ?? -1)"
            }
            for t in (0...10).map({ Double($0) / 10 }) {
                let first = try await reader.frame(t)
                print("OPENING first " + describe(first))
                if let second = try await single.confirmationFrame(after: first.time) {
                    let matched = ClipPreviewReader.corroborates(photo, index: 0, in: first, with: second)
                    print("OPENING next " + describe(second) + " corroborated=\(matched)")
                }
            }
        }
        let opening = try XCTUnwrap(selected)
        XCTAssertEqual(opening.checkedSetup, true)
        XCTAssertTrue((0...1).contains(opening.requestedTime))
        let start = try await reader.frame(opening.requestedTime)
        XCTAssertEqual(photo.match(in: start), 0)
        let duration = try await single.duration()
        let review = try await reader.analyze(selection: opening, duration: duration) { _ in }
        if opening.requestedTime > 0 { XCTAssertEqual(review.checkedSetup, true) }
        XCTAssertEqual(review.completions.count, 3)
        XCTAssertNil(review.stopReason)
    }

    func testVisionReferenceDeclinesBothCopiesOfTheSameLifter() async throws {
        func reader(_ name: String) throws -> ClipPoseReader {
            ClipPoseReader(asset: try movie(name), station: GymStation.rack.rawValue)
        }
        let single = try reader("squat-observed")
        let pair = try await reader("squat-two-lanes").frame(0)
        XCTAssertGreaterThanOrEqual(pair.people.count, 2)
        var cue: TrainingAppearance?
        for time in [0.0, 0.25, 0.5, 0.75, 1] {
            let photo = try await single.frame(time)
            guard photo.people.count == 1, let first = TrainingAppearance(frame: photo, person: 0) else { continue }
            cue = first
            break
        }
        let reference = try XCTUnwrap(cue)
        XCTAssertNil(reference.match(in: pair))
        let preview = ClipPreviewReader(url: try movie("squat-observed").url, station: GymStation.rack.rawValue)
        // The first requested sample at +0.20 s can precede our lower
        // bound. Even then the first valid 24 fps sample must be frame 5.
        let anchor = try await single.frame(3.5)
        let decoded = try await preview.confirmationFrame(after: anchor.time)
        let check = try XCTUnwrap(decoded)
        XCTAssertEqual(check.time - anchor.time, 5.0 / 24, accuracy: 1.0 / 600)
        var observations = [String]()
        for time in [3.5, 3.75, 4.0, 6.5, 6.75] {
            let next = try await single.frame(time)
            guard next.people.count == 1 else { continue }
            let usable = try await preview.usablePeople(in: next)
            if await preview.photoDecision(reference, in: next, usable: usable) == .suggest(0) { return }
            guard let second = try await preview.confirmationFrame(after: next.time) else {
                observations.append("t=\(next.time) no valid second sample")
                continue
            }
            observations.append("t=\(next.time) dt=\(second.time - next.time) usable=\(usable.contains(0))"
                              + " first=\(reference.match(in: next) == 0) second=\(reference.match(in: second) == 0)"
                              + " count=\(second.people.count)")
        }
        XCTFail("未能从后续深蹲准备姿势重新找到同一件上衣和短裤 \(observations)")
    }
    #endif
}
