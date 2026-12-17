import Foundation
import XCTest
#if os(iOS)
@testable import Fitness
#endif

final class BilateralTimingTests: XCTestCase {
    private func arms(_ left: Set<Int>, _ right: Set<Int>, hidden: Set<Int> = []) -> MotionReview {
        var motion = BilateralMovementTrack()
        for tick in 0..<32 {
            let a = LimbSample(angle: left.contains(tick) ? 90 : 165, score: 0.88)
            let b = LimbSample(angle: right.contains(tick) ? 88 : 170, score: 0.81)
            motion.add(left: a, right: hidden.contains(tick) ? nil : b, at: Double(tick) / 8)
        }
        return motion.review(start: 0, end: 3.875, samples: 32, stop: nil, processingSeconds: 0)
    }

    func testAlternatingArmsCannotCreateOneBilateralRepetition() {
        for result in [arms([4,5,6], [15,16,17]), arms([15,16,17], [4,5,6])] {
            XCTAssertEqual(result.stopReason, .inconsistentArms)
            XCTAssertTrue(result.interrupted)
            XCTAssertEqual(result.completions, [])
            XCTAssertEqual(result.cycles, [])
        }
    }

    func testMatchingFirstRepetitionDoesNotHideASeparateFinalReturn() {
        let result = arms([4,5,6,12,13,14], [4,5,6,16,17,18])
        XCTAssertEqual(result.stopReason, .inconsistentArms, "A shared instant of extension is not a shared rep")
        XCTAssertTrue(result.completions.isEmpty)
    }

    func testPartialTimingOverlapToleratesAnOffsetWithoutCombiningTheTwoSides() {
        let result = arms([4,5,6,12,13,14], [5,6,7,11,12,13])
        XCTAssertNil(result.stopReason)
        XCTAssertEqual(result.completions, [0.875, 1.875])
    }

    func testUnseenFarArmDoesNotVetoAnUninterruptedVisibleArm() {
        let result = arms([4,5,6,12,13,14], [], hidden: Set(0..<32))
        XCTAssertNil(result.stopReason)
        XCTAssertEqual(result.completions, [0.875, 1.875])
        XCTAssertEqual(result.visibleSamples, 32)
    }
}
