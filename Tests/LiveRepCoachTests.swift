import XCTest
import Vision
import AVFoundation
#if os(iOS)
@testable import Fitness
#endif

final class LiveRepCoachTests: XCTestCase {
    func testPhotoMatchCoachRequiresCurrentSubjectAndNoBystander() throws {
        var frame = try setup(0)
        let ref = try XCTUnwrap(TrainingAppearance(frame: frame, person: 0))
        var coach = LiveRepCoach(reference: ref, station: .rack)
        XCTAssertNil(coach.consume(frame))
        frame = try setup(0.125)
        XCTAssertEqual(coach.consume(frame), .matched)
        let pair = PoseFrame(image: frame.image, people: frame.people + frame.people, time: 0.25)
        XCTAssertEqual(coach.consume(pair), .lost)
        XCTAssertNil(coach.consume(try setup(0.375)))
        XCTAssertNil(coach.consume(try setup(0.5)))
        XCTAssertTrue(coach.stopped)
    }

    func testSameOutfitCannotMoveToTheNextLaneBeforeOrAfterVoiceStarts() throws {
        let first = try setup(0)
        let ref = try XCTUnwrap(TrainingAppearance(frame: first, person: 0))
        for dx in [-0.09, 0.09] {
            for phase in ["pending", "missing", "confirmed"] {
                var coach = LiveRepCoach(reference: ref, station: .rack)
                XCTAssertNil(coach.consume(first))
                var time = 0.125
                if phase == "missing" {
                    XCTAssertNil(coach.consume(PoseFrame(image: first.image, people: [], time: time)))
                    time += 0.125
                } else if phase == "confirmed" {
                    XCTAssertEqual(coach.consume(try setup(time)), .matched)
                    time += 0.125
                }
                let other = try setup(time, offset: dx)
                // Both outfit matching and the ordinary reach gate still pass.
                XCTAssertEqual(ref.match(in: other), 0)
                XCTAssertEqual(first.people[0].torso.uniqueMatch(in: other.association.torsos), 0)
                XCTAssertEqual(coach.consume(other), .lost, phase)
                XCTAssertTrue(coach.stopped)
                XCTAssertNil(coach.consume(try setup(time + 0.125, offset: dx)))
                XCTAssertNil(coach.consume(try setup(time + 0.25)))
                XCTAssertNil(coach.consume(try setup(time + 0.375)))
            }
        }
    }

    func testNearbyStartAndFreshRecordingCanUseTheirOwnPositions() throws {
        let ref = try XCTUnwrap(TrainingAppearance(frame: setup(0), person: 0))
        for dx in [-0.20, 0.0, 0.20] {
            var coach = LiveRepCoach(reference: ref, station: .airSquat)
            XCTAssertNil(coach.consume(try setup(0, offset: dx)))
            XCTAssertEqual(coach.consume(try setup(0.125, offset: dx + 0.012)), .matched)
            XCTAssertFalse(coach.stopped)
        }
    }

    private func setup(_ t: Double, offset: CGFloat = 0) throws -> PoseFrame {
        let ctx = try XCTUnwrap(CGContext(data: nil, width: 400, height: 600, bitsPerComponent: 8, bytesPerRow: 0,
                                           space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        ctx.setFillColor(red: 0.15, green: 0.4, blue: 0.8, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 600))
        ctx.setFillColor(red: 0.1, green: 0.1, blue: 0.12, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 378))
        let image = try XCTUnwrap(ctx.makeImage())
        let names: [VNHumanBodyPoseObservation.JointName] = [
            .leftShoulder, .leftHip, .leftKnee, .leftAnkle, .rightShoulder, .rightHip, .rightKnee, .rightAnkle
        ]
        var joints: [VNHumanBodyPoseObservation.JointName: PosePerson.Joint] = [:]
        for (i, name) in names.enumerated() {
            let p = CGPoint(x: offset + (i < 4 ? 0.45 : 0.55), y: 0.85 - 0.22 * CGFloat(i % 4))
            joints[name] = .init(location: p, confidence: 0.97)
        }
        let subject = PosePerson(joints: joints, torso: .init(center: CGPoint(x: offset + 0.5, y: 0.74), span: 0.22),
                                 box: CGRect(x: offset + 0.4, y: 0.5, width: 0.2, height: 0.4))
        return PoseFrame(image: image, people: [subject], time: t)
    }

    func testLostStartAndLongGapCannotReuseTheFirstOutfitMatch() throws {
        let start = try setup(0)
        let ref = try XCTUnwrap(TrainingAppearance(frame: start, person: 0))
        var coach = LiveRepCoach(reference: ref, station: .airSquat)
        XCTAssertNil(coach.consume(start))
        let blank = PoseFrame(image: start.image, people: [], time: 0.125)
        XCTAssertNil(coach.consume(blank))
        XCTAssertNil(coach.consume(try setup(0.25)))
        XCTAssertEqual(coach.consume(try setup(0.375)), .matched)
        XCTAssertEqual(coach.consume(try setup(0.875)), .lost)
        XCTAssertNil(coach.consume(try setup(1.0)))
    }

    func testSideViewIssueOnlyAfterBilateralReturn() {
        let angles = [173.0, 138, 117, 102, 96, 90, 87, 88, 112, 128, 142, 163]
        var tracker = LiveCoachSegment(pushup: false)
        let names: [VNHumanBodyPoseObservation.JointName] = [
            .leftShoulder, .leftHip, .leftAnkle, .rightShoulder, .rightHip, .rightAnkle
        ]
        for (i, angle) in angles.enumerated() {
            let up = i >= 8 ? 38.0 : 0.0
            let rise = i >= 8 ? 8.0 : 0.0
            let dx = sqrt(20000 - pow(100 - up + rise, 2))
            let p = [CGPoint(x: 300 - dx, y: 200 - rise), CGPoint(x: 300, y: 300 - up), CGPoint(x: 260, y: 440)]
            var joints: [VNHumanBodyPoseObservation.JointName: PosePerson.Joint] = [:]
            for (j, name) in names.enumerated() {
                let pt = p[j % 3]
                joints[name] = .init(location: CGPoint(x: pt.x / 640, y: 1 - pt.y / 480), confidence: 0.99)
            }
            let subject = PosePerson(joints: joints, torso: .init(center: .zero, span: 0.3), box: .zero)
            let limb = LimbSample(angle: angle, score: 0.98, points: [CGPoint(x: 0.3, y: 0.6),
                CGPoint(x: 0.2, y: 0.7), CGPoint(x: 0.35, y: 0.9)])
            let event = tracker.add(subject, width: 640, height: 480, time: Double(i) / 8, left: limb, right: limb)
            if i == angles.count - 1 { XCTAssertEqual(event, .returned(.hipsFirst)) }
            else { XCTAssertNil(event) }
        }
    }

    func testPreviousIssueAtStartCooldownAndNoLateSpeech() {
        var policy = LiveVoicePolicy(station: .rack, mode: .full, previous: .hipsFirst)
        XCTAssertNil(policy.handle(.returned(.hipsFirst), sampled: 0, now: 0.1))
        XCTAssertTrue(policy.handle(.matched, sampled: 1, now: 1.15)?.contains("上组") == true)
        XCTAssertNil(policy.handle(.returned(.hipsFirst), sampled: 2, now: 2.1))
        XCTAssertNotNil(policy.handle(.returned(.hipsFirst), sampled: 6, now: 6.1))
        XCTAssertNil(policy.handle(.returned(.hipsFirst), sampled: 12, now: 12.1))
        XCTAssertNil(policy.finish())
        XCTAssertNil(policy.handle(.matched, sampled: 16, now: 16.1))
    }

    func testRestOnlyLostPersonStaleAndWrongMovement() {
        for end in 0...3 {
            var policy = LiveVoicePolicy(station: .pushup, mode: .rest)
            XCTAssertNil(policy.handle(.matched, sampled: 0, now: 0.1))
            XCTAssertNil(policy.handle(.returned(end == 3 ? .hipsFirst : .hipsLow), sampled: 2, now: 2.2))
            if end == 1 { XCTAssertNil(policy.handle(.lost, sampled: 3, now: 3.1)) }
            if end == 2 { XCTAssertNil(policy.handle(.returned(.hipsLow), sampled: 3, now: 3.6)) }
            XCTAssertEqual(policy.finish() != nil, end == 0)
            XCTAssertNil(policy.finish())
        }
    }

    #if os(macOS)
    func testRecordedSquatAndCrossingUseTheTrainingPhoto() async throws {
        for name in ["squat-observed", "squat-crossing"] {
            let url = try XCTUnwrap(Bundle(for: LiveRepCoachTests.self).url(forResource: name, withExtension: "mp4"))
            let asset = AVURLAsset(url: url)
            let reader = ClipPoseReader(asset: asset, station: GymStation.rack.rawValue)
            let duration = try await asset.load(.duration).seconds
            var reference: TrainingAppearance?
            for time in [0.0, 0.25, 0.5, 0.75, 1] {
                let photo = try await reader.frame(time)
                if photo.people.count == 1, let usable = TrainingAppearance(frame: photo, person: 0) {
                    reference = usable
                    break
                }
            }
            let ref = try XCTUnwrap(reference)
            var coach = LiveRepCoach(reference: ref, station: .rack)
            var returns: [Double] = []
            var matched = false
            var lost: Double?
            var batch = reader.frameBatch()
            defer { batch.cancel() }
            for n in 0..<Int(duration * 8) {
                let t = Double(n) / 8
                guard let decoded = try await batch.image(at: t, before: duration) else { break }
                let time = decoded.actualTime.seconds
                let frame = try reader.detectPose(image: decoded.image, time: time)
                guard let event = coach.consume(frame) else { continue }
                print("FITNESS_LIVE \(name) time=\(time) event=\(event)")
                switch event {
                case .matched: matched = true
                case .returned(let cue): XCTAssertNil(cue); returns.append(time)
                case .lost: lost = time
                }
            }
            XCTAssertTrue(matched)
            if name == "squat-observed" {
                XCTAssertNil(lost)
                XCTAssertEqual(returns.count, 3)
                for (time, expected) in zip(returns, [3.25, 6.25, 9.25]) {
                    XCTAssertEqual(time, expected, accuracy: 0.5)
                }
            } else {
                XCTAssertTrue((3.625...4.75).contains(try XCTUnwrap(lost)))
                XCTAssertEqual(returns.count, 1)
                XCTAssertTrue(returns.allSatisfy { $0 < 3.625 })
            }
        }
    }
    #endif
}
