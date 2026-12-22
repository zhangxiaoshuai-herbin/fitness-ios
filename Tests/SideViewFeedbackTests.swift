import Foundation
import Vision
import XCTest
#if os(iOS)
@testable import Fitness
#endif

final class SideViewFeedbackTests: XCTestCase {
    private func pose(_ shoulder: CGPoint, _ hip: CGPoint, _ foot: CGPoint,
                      mirror: Bool = false, confidence: Float = 0.98, separation: Double = 4) -> PosePerson {
        let names: [VNHumanBodyPoseObservation.JointName] = [
            .leftShoulder, .leftHip, .leftAnkle, .rightShoulder, .rightHip, .rightAnkle
        ]
        var joints: [VNHumanBodyPoseObservation.JointName: PosePerson.Joint] = [:]
        for (i, name) in names.enumerated() {
            let point = [shoulder, hip, foot][i % 3]
            let x = (point.x + (i >= 3 ? separation : 0)) / 640
            let position = CGPoint(x: mirror ? 1 - x : x, y: 1 - point.y / 480)
            joints[name] = .init(location: position, confidence: i == 5 ? confidence : 0.98)
        }
        return PosePerson(joints: joints, torso: TorsoLocation(center: .zero, span: 0.2), box: .zero)
    }

    private func squat(_ rise: Double, _ up: Double, foot: Double = 440) -> PosePerson {
        // Hold torso length fixed as the trunk rotates forward.
        let vertical = 100 - up + rise
        let horizontal = sqrt(20_000 - vertical * vertical)
        return pose(CGPoint(x: 300 - horizontal, y: 200 - rise), CGPoint(x: 300, y: 300 - up),
                    CGPoint(x: 260, y: foot))
    }

    private func push(_ offset: Double, mirror: Bool = false, quality: Float = 0.98, width: Double = 4) -> PosePerson {
        pose(CGPoint(x: 100, y: 250), CGPoint(x: 260, y: 250 + offset), CGPoint(x: 500, y: 250),
             mirror: mirror, confidence: quality, separation: width)
    }

    private var review: MotionReview {
        let frame = BendFrame(time: 1, angle: 85, points: Array(repeating: CGPoint(x: 0.3, y: 0.2), count: 3))
        let cycle = ObservedCycle(start: 0.25, bent: 0.75, end: 1.875, bendFrame: frame)
        return MotionReview(start: 0, end: 2, completions: [1.875], visibleSamples: 17,
                            samples: 17, interrupted: false, cycles: [cycle])
    }

    private func track(_ poses: [PosePerson], pushup: Bool = false, step: Double = 0.125) -> SideViewTrack {
        var track = SideViewTrack(pushup: pushup)
        for (i, person) in poses.enumerated() {
            track.add(person, width: 640, height: 480, at: 1 + Double(i) * step)
        }
        return track
    }

    func testLivePushupsDoNotReuseTheLastRepetitionsEvidence() {
        let angles = [170.0, 135, 109, 96, 91, 92, 97, 114, 130, 161]
        var tracker = LiveCoachSegment(pushup: true)
        let cases: [(Double, Float, SideViewCue.Issue?)] = [
            (42, 0.98, .hipsLow), (0, 0.98, nil), (-42, 0.98, .hipsHigh), (42, 0.3, nil)
        ]
        var tick = 0
        for (offset, quality, issue) in cases {
            let person = push(offset, quality: quality)
            for (index, angle) in angles.enumerated() {
                let limb = LimbSample(angle: angle, score: 0.98,
                                      points: Array(repeating: CGPoint(x: 0.2, y: 0.3), count: 3))
                let result = tracker.add(person, width: 640, height: 480, time: Double(tick) / 8,
                                         left: limb, right: limb)
                tick += 1
                if index == angles.count - 1 { XCTAssertEqual(result, .returned(issue)) }
                else { XCTAssertNil(result) }
            }
        }
    }

    func testSquatRequiresStableFootAndTwoFramesAfterDeepestBend() {
        let start = squat(0, 0), first = squat(5, 30), second = squat(8, 38)
        XCTAssertEqual(track([start, first, second]).firstCue(in: review),
                       SideViewCue(issue: .hipsFirst, index: 0, time: 1.25))
        XCTAssertNil(track([start, first]).firstCue(in: review))
        XCTAssertNil(track([start, first, squat(10, 40, foot: 410)]).firstCue(in: review))
        XCTAssertNil(track([start, squat(30, 30), squat(40, 40)]).firstCue(in: review))
        XCTAssertNil(track([start, first, second], step: 0.25).firstCue(in: review))
    }

    func testPushupRespectsDirectionRegardlessOfFacingAndDiscardsAmbiguity() {
        for mirror in [false, true] {
            for delta in [42.0, -42.0] {
                let person = push(delta, mirror: mirror)
                XCTAssertEqual(track([person, person], pushup: true).firstCue(in: review)?.issue,
                               delta > 0 ? .hipsLow : .hipsHigh)
            }
        }
        for gap in [push(42, quality: 0.4), push(42, width: 120), push(0), push(-42)] {
            XCTAssertNil(track([push(42), gap, push(42)], pushup: true).firstCue(in: review))
        }
    }

    func testNoCueAfterInterruptionOrAcrossRepBoundary() {
        let frames = track([push(42), push(42)], pushup: true)
        let stopped = MotionReview(start: 0, end: 2, completions: review.completions, visibleSamples: 17,
                                   samples: 17, interrupted: true, cycles: review.cycles)
        XCTAssertNil(frames.firstCue(in: stopped))
        var cycles = review.cycles
        cycles?[0].end = 1.125
        let shortened = MotionReview(start: 0, end: 2, completions: [1.125], visibleSamples: 17,
                                      samples: 17, interrupted: false, cycles: cycles)
        XCTAssertNil(frames.firstCue(in: shortened))
    }

    func testLegacyReviewAndNewReviewRoundTripWithoutProfiles() throws {
        func roundTrip(_ motion: MotionReview) throws -> MotionReview {
            let data = try JSONEncoder().encode(motion)
            XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("profile"))
            return try JSONDecoder().decode(MotionReview.self, from: data)
        }
        var motion = review
        XCTAssertNil(try roundTrip(motion).sideViewCue)
        motion.sideViewCue = track([push(42), push(42)], pushup: true).firstCue(in: motion)
        XCTAssertEqual(try roundTrip(motion).sideViewCue?.time, 1.125)
    }
}
