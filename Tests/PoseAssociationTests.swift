import XCTest
@testable import Fitness

final class PoseAssociationTests: XCTestCase {
    func testInterruptedAnalysisDescribesOnlyObservedRepetitions() {
        let missing = MotionReview(start: 0, end: 2.5, completions: [], visibleSamples: 11, samples: 11, interrupted: true)
        XCTAssertEqual(missing.headline, "跟踪中断，本组次数待核对")
        let partial = MotionReview(start: 2, end: 5, completions: [4], visibleSamples: 11, samples: 11, interrupted: true)
        XCTAssertEqual(partial.headline, "中断前确认 1 次完整往返")
    }
    func testAnglesUseDegreesAndIgnoreCoincidentJoints() throws {
        let a = CGPoint(x: 10, y: 10), joint = CGPoint(x: 20, y: 10)
        XCTAssertEqual(try XCTUnwrap(JointGeometry.angle(from: a, through: joint, to: CGPoint(x: 20, y: 35))), 90, accuracy: 1e-8)
        XCTAssertEqual(try XCTUnwrap(JointGeometry.angle(from: a, through: joint, to: CGPoint(x: 30, y: 10))), 180, accuracy: 1e-8)
        XCTAssertNil(JointGeometry.angle(from: joint, through: joint, to: a))
    }

    private func frame(_ centers: [Double], width: Double = 0.06) -> PoseAssociation {
        PoseAssociation(torsos: centers.map { TorsoLocation(center: CGPoint(x: $0, y: 0.5), span: 0.25) },
                        boxes: centers.map { CGRect(x: $0 - width / 2, y: 0.4, width: width, height: 0.2) })
    }

    func testDoesNotFollowRemainingPersonWhenTwoCouldBeThePredecessor() {
        let old = frame([0.40, 0.56])
        let next = frame([0.48])
        XCTAssertNil(old.successor(of: 0, in: next, tracked: next.boxes[0]))
    }

    func testRejectsOverlappingTorsosAndTrackerContainingABystander() {
        XCTAssertFalse(frame([0.40, 0.42], width: 0.12).isDistinct(0))
        let old = frame([0.40, 0.70])
        let next = frame([0.68, 0.41])
        XCTAssertEqual(old.successor(of: 0, in: next, tracked: next.boxes[1]), 1)
        XCTAssertNil(old.successor(of: 0, in: next, tracked: next.boxes[0].union(next.boxes[1])))
        XCTAssertNil(old.successor(of: 0, in: frame([]), tracked: next.boxes[1]))
    }

    func testRepPlaybackStartsAtObservedExtensionAfterRest() throws {
        var movement = MovementCycle()
        for (index, angle) in [160.0, 160, 160, 130, 90, 82, 110, 155].enumerated() {
            _ = movement.add(angle: angle, at: Double(index))
        }
        let cycle = try XCTUnwrap(movement.lastCompletion)
        XCTAssertEqual(cycle, ObservedCycle(start: 2, bent: 4, end: 7))
        let report = MotionReview(start: 0, end: 7, completions: [7], visibleSamples: 8,
                                  samples: 8, interrupted: false, cycles: [cycle])
        let restored = try JSONDecoder().decode(MotionReview.self, from: JSONEncoder().encode(report))
        XCTAssertEqual(restored.playbackStart(for: 0), 1.75)
        let json = #"{"start":5,"end":7,"completions":[6],"visibleSamples":8,"samples":8,"interrupted":true}"#
        let old = try JSONDecoder().decode(MotionReview.self, from: Data(json.utf8))
        XCTAssertEqual(old.playbackStart(for: 0), 5)
        XCTAssertNil(old.cycles)
    }

    func testTempoExcludesRestBetweenRepsAndSuppressesLowCoverage() throws {
        let cycles = [ObservedCycle(start: 1, bent: 2, end: 4), ObservedCycle(start: 10, bent: 10.5, end: 11)]
        let review = MotionReview(start: 0, end: 11, completions: [4,11], visibleSamples: 40, samples: 45,
                                  interrupted: true, cycles: cycles)
        let tempo = try XCTUnwrap(review.tempo)
        XCTAssertEqual(tempo.median, 2)
        XCTAssertEqual(tempo.longestIndex, 0)
        XCTAssertEqual(tempo.shortest, 1)
        XCTAssertEqual(tempo.longest, 3)
        XCTAssertNil(MotionReview(start: 0, end: 11, completions: [4,11], visibleSamples: 5, samples: 45,
                                  interrupted: true, cycles: cycles).tempo)
    }
}
