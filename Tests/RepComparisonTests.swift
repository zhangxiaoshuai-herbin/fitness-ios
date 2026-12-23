import Foundation
import XCTest
#if os(iOS)
@testable import Fitness
#endif

final class RepComparisonTests: XCTestCase {
    private let joints = [CGPoint(x: 0.2, y: 0.5), CGPoint(x: 0.5, y: 0.5), CGPoint(x: 0.5, y: 0.8)]

    private func report(_ durations: [Double] = [1.5, 2, 1.75], angles: [Double?] = [],
                        start: Double = 0, end: Double = 20, visible: Int = 160,
                        interrupted: Bool = false) -> MotionReview {
        let cycles = durations.enumerated().map { index, duration in
            let onset = Double(1 + 4 * index)
            let angle = angles.indices.contains(index) ? angles[index] : nil
            let frame = angle.map { BendFrame(time: onset + 0.625, angle: $0, points: joints) }
            return ObservedCycle(start: onset, bent: onset + 0.25, end: onset + duration, bendFrame: frame)
        }
        return MotionReview(start: start, end: end, completions: cycles.map(\.end),
                            visibleSamples: visible, samples: 160, interrupted: interrupted, cycles: cycles)
    }

    func testAngleExtremesTakePriorityAndKeepRecordingOrder() throws {
        let motion = report([3, 2, 1, 1.75], angles: [90, 99.75, 95, 84.75])
        let pair = try XCTUnwrap(RepComparison(review: motion, confirmed: 4))
        XCTAssertEqual(pair.reason, .angle)
        XCTAssertTrue(pair.hasContrast)
        XCTAssertEqual([pair.first.index, pair.second.index], [1, 3])
        XCTAssertEqual(pair.angleDifference, 15)
        XCTAssertEqual(pair.durationDifference, 0.25)
        XCTAssertEqual(pair.title, "第 2 次和第 4 次")
        XCTAssertTrue(pair.summary.contains("比第 2 次小约 15°"))
        XCTAssertTrue(pair.detail.contains("拍摄位置"))
        let reversed = report([1, 1], angles: [78, 95.75])
        let other = try XCTUnwrap(RepComparison(review: reversed, confirmed: nil))
        XCTAssertEqual(other.angleDifference, 17.75)
        XCTAssertTrue(other.summary.contains("大约 18°"))
    }

    func testClearDurationExtremesAndTies() throws {
        let motion = report([2.25, 3, 2, 3], angles: [80.01, 95, 92, 92])
        let pair = try XCTUnwrap(RepComparison(review: motion, confirmed: nil))
        XCTAssertEqual(pair.reason, .duration)
        XCTAssertTrue(pair.hasContrast)
        XCTAssertEqual([pair.first.index, pair.second.index], [1, 2])
        XCTAssertEqual(pair.durationDifference, 1)
        XCTAssertEqual(pair.angleDifference, 3)
        XCTAssertTrue(pair.summary.contains("第 2 次往返比第 3 次多用约 1.0 秒"))
        let rounded = report([1.1, 1.8])
        XCTAssertEqual(RepComparison(review: rounded, confirmed: nil)?.reason, .duration)
    }

    func testSmallDifferencesAndIdenticalDurationsUseDistinctBookends() throws {
        for durations in [[1.5, 1.999, 1.7], [2, 2, 2]] {
            let motion = report(durations, angles: [88, 86, 91])
            let pair = try XCTUnwrap(RepComparison(review: motion, confirmed: 3))
            XCTAssertEqual(pair.reason, .firstAndLast)
            XCTAssertFalse(pair.hasContrast)
            XCTAssertEqual([pair.first.index, pair.second.index], [0, 2])
            let tempo = try XCTUnwrap(motion.tempo)
            XCTAssertTrue(tempo.summary.contains(durations[0] == 2 ? "用时接近" : "含中间休息"))
            XCTAssertTrue(pair.summary.contains(durations[0] == 2 ? "用时接近" : "分别用时约"))
            XCTAssertFalse(pair.summary.contains("半秒"))
        }
    }

    func testSamplingPhaseCannotTurnOneSquatRecordingIntoConflictingAdvice() throws {
        // Windows from the same recording with different first-frame offsets.
        for durations in [[2.125, 1.75, 1.625], [2.0, 1.75, 1.625], [2.125, 1.875, 1.75]] {
            let motion = report(durations, angles: [74, 76, 72])
            let tempo = try XCTUnwrap(motion.tempo)
            XCTAssertEqual(tempo.difference, .uncertain)
            let pair = try XCTUnwrap(RepComparison(review: motion, confirmed: 3))
            XCTAssertEqual(pair.reason, .firstAndLast)
            XCTAssertEqual([pair.first.index, pair.second.index], [0, 2])
            XCTAssertTrue(pair.summary.contains("分别用时约"))
            XCTAssertFalse(pair.summary.contains("接近"))
            XCTAssertNil(pair.splitSummary)
        }
    }

    func testProgressUsesEachFullCycleWithoutPausesOrBendThresholds() throws {
        let pair = try XCTUnwrap(RepComparison(review: report([1.25, 2.75]), confirmed: nil))
        XCTAssertEqual(pair.first.duration, 1.25)
        XCTAssertEqual(pair.second.duration, 2.75)
        XCTAssertEqual(pair.first.time(at: 0.5), 1.625)
        XCTAssertEqual(pair.second.time(at: 0.5), 6.375)
        XCTAssertEqual(pair.second.time(at: 1.0 / 3), 5 + 2.75 / 3, accuracy: 1e-12)
        for entry in [pair.first, pair.second] {
            for fraction in [0, -0.01, -Double.infinity, Double.nan] {
                XCTAssertEqual(entry.time(at: fraction), entry.cycle.start)
            }
            for fraction in [1.0, 1.25, Double.infinity] {
                XCTAssertEqual(entry.time(at: fraction), entry.cycle.end)
            }
        }
    }

    func testMissingStillAnywherePreventsSelectingByAngle() throws {
        let motion = report([2, 1.25, 1.75], angles: [78, 97, nil])
        let pair = try XCTUnwrap(RepComparison(review: motion, confirmed: nil))
        XCTAssertEqual(pair.reason, .duration)
        XCTAssertNil(pair.angleDifference)
        XCTAssertNotNil(pair.first.frame)
        XCTAssertNotNil(pair.second.frame)
        let legacy = try XCTUnwrap(RepComparison(review: report([1, 1]), confirmed: 2))
        XCTAssertNil(legacy.first.frame)
        XCTAssertNil(legacy.second.frame)
        XCTAssertEqual(legacy.reason, .firstAndLast)
    }

    func testBadFramesLoseOnlyAngleEvidence() throws {
        let invalid = [
            BendFrame(time: 1, angle: 75, points: joints),
            BendFrame(time: 2.5, angle: 75, points: joints),
            BendFrame(time: .nan, angle: 75, points: joints),
            BendFrame(time: 1.5, angle: .nan, points: joints),
            BendFrame(time: 1.5, angle: 106, points: joints),
            BendFrame(time: 1.5, angle: 0, points: joints),
            BendFrame(time: 1.5, angle: 75, points: joints, requestedTime: .nan),
            BendFrame(time: 1.5, angle: 75, points: joints, requestedTime: 1.3),
            BendFrame(time: 1.5, angle: 75, points: joints, requestedTime: 1.582)
        ]
        for frame in invalid {
            var motion = report([1.5, 2.5], angles: [75, 98])
            motion.cycles?[0].bendFrame = frame
            let pair = try XCTUnwrap(RepComparison(review: motion, confirmed: 2))
            XCTAssertEqual(pair.reason, .duration)
            XCTAssertNil(pair.first.frame)
            XCTAssertNil(pair.angleDifference)
        }
    }

    func testSquatFramesMayPrecedeDecoderRequestsByOneFrame() throws {
        var motion = report([2, 3.5])
        motion.cycles?[0].bendFrame = BendFrame(time: 2.249333333, angle: 95, points: joints, requestedTime: 2.291)
        motion.cycles?[1].bendFrame = BendFrame(time: 8.249333333, angle: 77, points: joints, requestedTime: 8.291)
        let pair = try XCTUnwrap(RepComparison(review: motion, confirmed: nil))
        XCTAssertEqual(pair.reason, .angle)
        XCTAssertEqual(pair.first.frame?.time, 2.249333333)
        XCTAssertEqual(pair.second.frame?.time, 8.249333333)
        XCTAssertEqual(pair.second.frame?.requestedTime, 8.291)
    }

    func testCollapsedOrOffscreenJointLinesCannotDriveSelection() throws {
        let a = joints[0], b = joints[1], c = joints[2]
        for points in [[a, b], [a, a, c], [a, b, b], [a, b, a], [a, b, CGPoint(x: 0.8, y: 0.5)],
                       [a, b, CGPoint(x: 0.5, y: 0.5001)], [a, b, CGPoint(x: 1.2, y: 0.8)],
                       [CGPoint(x: CGFloat.nan, y: 0.5), b, c]] {
            var motion = report([1, 1], angles: [77, 98])
            motion.cycles?[0].bendFrame = BendFrame(time: 1.5, angle: 77, points: points)
            let pair = try XCTUnwrap(RepComparison(review: motion, confirmed: 2))
            XCTAssertNil(pair.first.frame)
            XCTAssertNil(pair.angleDifference)
            XCTAssertEqual(pair.reason, .firstAndLast)
        }
    }

    func testRequiresWholeRecordingAndMatchingCountEvenAfterConfirmation() {
        XCTAssertNil(RepComparison(review: report(), confirmed: 4))
        XCTAssertNil(RepComparison(review: report(start: 0.5), confirmed: 3))
        var motion = report(start: 0.25)
        motion.requestedStart = 0.25
        XCTAssertNil(RepComparison(review: motion, confirmed: 3))
        motion = report()
        motion.requestedEnd = 20.125
        XCTAssertNil(RepComparison(review: motion, confirmed: 3))
        motion = report(start: 0.04)
        motion.requestedStart = 0
        XCTAssertNotNil(RepComparison(review: motion, confirmed: 3))
    }

    func testTrackingAndVisibilityWarningsOverrideMatchingCount() {
        XCTAssertNil(RepComparison(review: report(visible: 135), confirmed: 3))
        XCTAssertNil(RepComparison(review: report(visible: 161), confirmed: 3))
        XCTAssertNil(RepComparison(review: report(interrupted: true), confirmed: 3))
        var motion = report()
        motion.stopReason = .inconsistentArms
        XCTAssertNil(RepComparison(review: motion, confirmed: 3))
        motion = report()
        motion.skippedRanges = [TrackingGap(start: 3, end: 4, reason: .weakTrack)]
        XCTAssertNil(RepComparison(review: motion, confirmed: 3))
        motion = report()
        motion.unconfirmedBendTime = 12
        XCTAssertNil(RepComparison(review: motion, confirmed: 3))
        for gap in [0.375, -1, Double.nan] {
            motion = report()
            motion.longestJointGap = gap
            XCTAssertNil(RepComparison(review: motion, confirmed: 3))
        }
        motion = report()
        motion.longestJointGap = 0.125
        motion.longestJointGapStart = 19.99
        XCTAssertNil(RepComparison(review: motion, confirmed: 3))
    }

    func testMalformedAndMissingCycleTimesAreRejected() {
        for motion in [report([]), report([1]), report([0.25, 2]), report([5, 2]),
                       report([1, .nan]), report(end: .infinity), report(end: 9), report(start: -1)] {
            XCTAssertNil(RepComparison(review: motion, confirmed: nil))
        }
        var motion = report()
        motion.cycles?[0].end = 2
        XCTAssertNil(RepComparison(review: motion, confirmed: nil))
        motion = report()
        motion.cycles?[1] = ObservedCycle(start: 5, bent: .nan, end: 7)
        XCTAssertNil(RepComparison(review: motion, confirmed: nil))
        motion = report()
        motion.cycles = nil
        XCTAssertNil(RepComparison(review: motion, confirmed: nil))
    }

    func testObservedRepresentativeStillsSurviveDecoderRounding() throws {
        var track = BilateralMovementTrack()
        let series: [Double] = [165, 114, 90, 88, 92, 125, 155, 165, 114, 75, 73, 77, 125, 155]
        for (index, angle) in series.enumerated() {
            let request = Double(index) / 8
            let sample = LimbSample(angle: angle, score: 0.95, points: joints)
            track.add(left: sample, right: nil, at: request + 0.04, requestedTime: request)
        }
        let review = track.review(start: 0.04, end: 1.665, samples: series.count, stop: nil, processingSeconds: 1)
        let pair = try XCTUnwrap(RepComparison(review: review, confirmed: 2))
        XCTAssertEqual(pair.reason, .angle)
        XCTAssertEqual(pair.angleDifference, 15)
        XCTAssertEqual(pair.first.frame?.requestedTime, 0.25)
        XCTAssertEqual(pair.second.frame?.requestedTime, 1.125)
    }
}
