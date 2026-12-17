import Foundation
import XCTest
#if os(iOS)
@testable import Fitness
#endif

final class RepBreakdownTests: XCTestCase {
    private let joints = [CGPoint(x: 0.2, y: 0.5), CGPoint(x: 0.5, y: 0.5), CGPoint(x: 0.5, y: 0.8)]

    private func cycle(_ start: Double, _ still: Double, _ end: Double, angle: Double = 80) -> ObservedCycle {
        ObservedCycle(start: start, bent: start + 0.125, end: end,
                      bendFrame: BendFrame(time: still, angle: angle, points: joints, requestedTime: still + 0.04))
    }

    private func review(_ cycles: [ObservedCycle]) -> MotionReview {
        MotionReview(start: 0, end: 16, completions: cycles.map(\.end), visibleSamples: 128, samples: 128,
                     interrupted: false, cycles: cycles)
    }

    func testObservedSquatsUseActualStillTimeAndDoNotExaggerateDifferences() throws {
        // Same three observed windows as the simulator's squat-observed recording.
        let motion = review([cycle(1.1243, 2.249333, 3.2493, angle: 61),
                             cycle(4.3743, 5.249333, 6.3743, angle: 63),
                             cycle(7.4993, 8.249333, 9.2493, angle: 59)])
        let pair = try XCTUnwrap(RepComparison(review: motion, confirmed: 3))
        let splits = try XCTUnwrap(pair.breakdowns)
        XCTAssertEqual(splits.count, 3)
        XCTAssertNil(pair.splitSummary)
        for (index, item) in try XCTUnwrap(motion.cycles).enumerated() {
            let split = splits[index]
            let still = try XCTUnwrap(item.bendFrame).time
            XCTAssertEqual(split.range(for: .whole), item.start...item.end)
            XCTAssertEqual(split.range(for: .approach), item.start...still)
            XCTAssertEqual(split.range(for: .returning), still...item.end)
            XCTAssertNotEqual(split.range(for: .approach).upperBound, item.bent)
            XCTAssertEqual(split.duration(for: .approach) + split.duration(for: .returning),
                           split.duration(for: .whole), accuracy: 0.000_001)
        }
    }

    func testBothSegmentsMayDifferEvenWhenTotalTimesMatch() throws {
        let motion = review([cycle(0, 0.75, 2), cycle(3, 4.25, 5)])
        let pair = try XCTUnwrap(RepComparison(review: motion, confirmed: nil))
        XCTAssertEqual(pair.reason, .firstAndLast)
        let note = try XCTUnwrap(pair.splitSummary)
        XCTAssertTrue(note.contains("「到定格」这段，第 2 次比第 1 次多用约 0.5 秒"))
        XCTAssertTrue(note.contains("「定格到回位」这段，第 1 次比第 2 次多用约 0.5 秒"))
        let smaller = review([cycle(0, 0.75, 2), cycle(3, 4.249, 5)])
        XCTAssertNil(try XCTUnwrap(RepComparison(review: smaller, confirmed: nil)).splitSummary)
    }

    func testOnlyCompareTheDisplayedPairAndTheSectionWithEnoughDifference() throws {
        let motion = review([cycle(0, 0.5, 3, angle: 86), cycle(4, 5, 6, angle: 98),
                             cycle(8, 9, 10.75, angle: 70), cycle(12, 12.5, 13, angle: 80)])
        let pair = try XCTUnwrap(RepComparison(review: motion, confirmed: 4))
        XCTAssertEqual(pair.reason, .angle)
        XCTAssertEqual([pair.first.index, pair.second.index], [1, 2])
        XCTAssertEqual(pair.splitSummary, "「定格到回位」这段，第 3 次比第 2 次多用约 0.8 秒。")
    }

    func testNoSplitIfEvenOneUnselectedRepLacksReliableOrPlayableFrames() throws {
        let first = cycle(0, 0.75, 2), last = cycle(6, 7, 8)
        let middle = cycle(3, 4, 5)
        var missing = middle
        missing.bendFrame = nil
        var collapsed = middle
        collapsed.bendFrame = BendFrame(time: 4, angle: 80, points: Array(repeating: .zero, count: 3))
        var shifted = middle
        shifted.bendFrame?.requestedTime = 4.25
        let beforeThreshold = ObservedCycle(start: 3, bent: 4.5, end: 5, bendFrame: middle.bendFrame)
        for bad in [missing, collapsed, shifted, beforeThreshold, cycle(3, 3.125, 5),
                    cycle(3, 4.875, 5), cycle(3, .nan, 5), cycle(3, 4, 5, angle: 108)] {
            let pair = try XCTUnwrap(RepComparison(review: review([first, bad, last]), confirmed: 3))
            XCTAssertEqual([pair.first.index, pair.second.index], [0, 2])
            XCTAssertNil(pair.breakdowns)
            XCTAssertNil(pair.splitSummary)
        }
    }

    func testWholeSetValidationCannotBeBypassedBySupplyingTwoGoodFrames() {
        let motion = review([cycle(1, 2, 3), cycle(4, 5.5, 6)])
        XCTAssertNil(RepComparison(review: motion, confirmed: 1))
        var incomplete = motion
        incomplete.requestedEnd = 16
        XCTAssertNil(RepComparison(review: incomplete, confirmed: 2))
        incomplete = motion
        incomplete.skippedRanges = [TrackingGap(start: 3, end: 4, reason: .weakTrack)]
        XCTAssertNil(RepComparison(review: incomplete, confirmed: 2))
        incomplete = motion
        incomplete.longestJointGap = 0.375
        XCTAssertNil(RepComparison(review: incomplete, confirmed: 2))
    }
}
