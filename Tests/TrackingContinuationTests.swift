import XCTest
@testable import Fitness

final class TrackingContinuationTests: XCTestCase {
    private func cycle(_ start: Double) -> ObservedCycle {
        let frame = BendFrame(time: start + 0.5, angle: 90, points: [.zero, .zero, .zero])
        return ObservedCycle(start: start, bent: start + 0.5, end: start + 1, bendFrame: frame)
    }

    private func segment(_ start: Double, _ end: Double, _ cycles: [ObservedCycle],
                         stop: TrackingStop? = nil, limit: Double? = nil) -> MotionReview {
        MotionReview(start: start, end: end, completions: cycles.map(\.end), visibleSamples: 15,
                     samples: 16, interrupted: stop != nil, processingSeconds: 1.25,
                     cycles: cycles, stopReason: stop, requestedStart: start, requestedEnd: limit)
    }

    private func selection(_ review: MotionReview, at time: Double, frame: Double? = nil) -> ClipAnalysisSelection {
        ClipAnalysisSelection(requestedTime: time, frameTime: frame ?? time,
                              torso: TorsoLocation(center: CGPoint(x: 0.5, y: 0.5), span: 0.2),
                              requestedEnd: review.requestedEnd, resumeAfter: review.end)
    }

    func testRejoinsOnlyObservedCyclesAndPreservesDiagnosticsAndReplayBoundaries() throws {
        var first = segment(0.5, 3, [cycle(1)], stop: .uncertainMatch, limit: 9)
        first.longestJointGap = 0.375
        first.longestJointGapStart = 2
        first.unconfirmedBendTime = 2.75
        let request = selection(first, at: 4, frame: 4.04)
        var next = segment(4.04, 8.875, [cycle(4.04), cycle(6)], limit: 9)
        next.requestedStart = 4
        next.longestJointGap = 0.5
        next.longestJointGapStart = 5.25
        let merged = try XCTUnwrap(first.continuing(with: next, selection: request))
        XCTAssertEqual(merged.start, first.start)
        XCTAssertEqual(merged.end, next.end)
        XCTAssertEqual(merged.requestedStart, 0.5)
        XCTAssertEqual(merged.requestedEnd, 9)
        XCTAssertEqual(merged.completions, first.completions + next.completions)
        XCTAssertEqual(merged.cycles, [cycle(1), cycle(4.04), cycle(6)])
        XCTAssertEqual(merged.skippedRanges, [TrackingGap(start: 3, end: 4.04, reason: .uncertainMatch)])
        XCTAssertEqual(merged.longestJointGap, 0.5)
        XCTAssertEqual(merged.longestJointGapStart, 5.25)
        XCTAssertEqual(merged.unconfirmedBendTime, 2.75)
        XCTAssertEqual(merged.processingSeconds, 2.5)
        XCTAssertEqual(merged.samples, 32)
        XCTAssertEqual(merged.visibleSamples, 30)
        XCTAssertEqual(merged.reviewLink.time, 2)
        XCTAssertEqual(merged.playbackStart(for: 0), 0.75)
        XCTAssertEqual(merged.playbackStart(for: 1), 4.04)
        XCTAssertFalse(merged.interrupted)
        XCTAssertFalse(merged.canResumeTracking)
        XCTAssertTrue(merged.headline.contains("整组待核对"))
        XCTAssertNil(merged.tempo)
        XCTAssertNil(merged.comparableTempo(confirmed: 3))
        XCTAssertTrue(merged.bendHighlights.isEmpty)
    }

    func testMultipleInterruptionsSurviveRelaunchWithoutRecountingOrComparingAcrossGaps() throws {
        let first = segment(0, 2, [cycle(0)], stop: .weakTrack)
        let middle = segment(2.25, 4, [cycle(2.25)], stop: .personMissing)
        let request = selection(first, at: 2.25)
        let merged = try XCTUnwrap(first.continuing(with: middle, selection: request))
        XCTAssertEqual(merged.reviewLink.time, 3)
        XCTAssertTrue(merged.headline.contains("再次中断"))
        XCTAssertFalse(merged.acceptsContinuation(request))
        let restored = try JSONDecoder().decode(MotionReview.self, from: JSONEncoder().encode(merged))
        XCTAssertEqual(restored, merged)
        let encoded = try JSONEncoder().encode(selection(restored, at: 5))
        let resume = try JSONDecoder().decode(ClipAnalysisSelection.self, from: encoded)
        let final = try XCTUnwrap(restored.continuing(with: segment(5, 7, [cycle(5)]), selection: resume))
        XCTAssertEqual(final.completions, [1, 3.25, 6])
        XCTAssertEqual(final.skippedRanges?.map(\.reason), [.weakTrack, .personMissing])
        XCTAssertEqual(final.trackingGapRange, 2...2.25)
        XCTAssertEqual(final.reviewLink.time, 1)
        XCTAssertEqual(final.playbackStart(for: 2), 5)
        XCTAssertTrue(final.hasUsableCoverage)
        XCTAssertTrue(final.needsCoverageReview)
        XCTAssertTrue(final.needsCountCheck)
        XCTAssertNil(final.comparableTempo(confirmed: 3))
        XCTAssertTrue(final.bendHighlights.isEmpty)
    }

    func testAReselectionNeverConnectsHalfRepetitionsOrCountsBlindTimeAsCoverage() throws {
        func observation(_ offset: Double, _ angles: [Double], stop: TrackingStop?) -> MotionReview {
            var track = BilateralMovementTrack()
            for (i, angle) in angles.enumerated() {
                let sample = LimbSample(angle: angle, score: 1)
                track.add(left: sample, right: sample, at: offset + Double(i) / 8)
            }
            var result = track.review(start: offset, end: offset + Double(angles.count - 1) / 8,
                                      samples: angles.count, stop: stop, processingSeconds: 1)
            result.requestedStart = offset
            return result
        }
        let first = observation(0, [165, 90, 85], stop: .personMissing)
        XCTAssertTrue(first.canResumeTracking)
        var tail = observation(20, [85, 90, 165], stop: nil)
        tail.processingSeconds = nil
        let isolated = try XCTUnwrap(first.continuing(with: tail, selection: selection(first, at: 20)))
        XCTAssertTrue(isolated.completions.isEmpty)
        XCTAssertFalse(isolated.hasUsableCoverage)
        XCTAssertNil(isolated.processingSeconds)
        let extended = observation(20, [85, 90, 165, 165, 90, 85, 165], stop: nil)
        let one = try XCTUnwrap(first.continuing(with: extended, selection: selection(first, at: 20)))
        XCTAssertEqual(one.completions, [20.75])
        let prior = segment(0, 3, [cycle(1)], stop: .weakTrack)
        let noNewCycle = try XCTUnwrap(prior.continuing(with: tail, selection: selection(prior, at: 20)))
        XCTAssertEqual(noNewCycle.completions, prior.completions)
    }

    func testSelectionMustBelongToTheCurrentStopAndOriginalWindow() {
        var first = segment(0, 2.25, [], stop: .weakTrack, limit: 4)
        XCTAssertEqual(first.nextTrackingStart, 2.5)
        XCTAssertTrue(first.acceptsContinuation(selection(first, at: 2.75, frame: 2.8)))
        for time in [2.25, 2.49, 2.6, 3.0, Double.nan, Double.infinity] {
            XCTAssertFalse(first.acceptsContinuation(selection(first, at: time)))
        }
        for frame in [2.25, 2.4, 2.61, Double.nan] {
            XCTAssertFalse(first.acceptsContinuation(selection(first, at: 2.5, frame: frame)))
        }
        var wrong = selection(first, at: 2.5)
        wrong.resumeAfter = nil
        XCTAssertFalse(first.acceptsContinuation(wrong))
        wrong.resumeAfter = 2
        XCTAssertFalse(first.acceptsContinuation(wrong))
        wrong.resumeAfter = first.end
        wrong.requestedEnd = nil
        XCTAssertFalse(first.acceptsContinuation(wrong))
        first.requestedEnd = 3.74
        XCTAssertFalse(first.canResumeTracking)
        XCTAssertEqual(segment(0, 2.249, [], stop: .weakTrack).nextTrackingStart, 2.25)
        for reason in [TrackingStop.frameGap, .inconsistentArms, .inconsistentLegs] {
            XCTAssertFalse(segment(0, 3, [], stop: reason).canResumeTracking)
        }
    }

    func testInvalidEvidenceMissingCyclesAndStaleResultsAreNotMerged() throws {
        let first = segment(0, 3, [cycle(0)], stop: .uncertainMatch)
        let request = selection(first, at: 4)
        var legacy = first
        legacy.cycles = nil
        XCTAssertFalse(legacy.canResumeTracking)
        let overlap = segment(0, 3, [cycle(0), cycle(0.5)], stop: .weakTrack)
        XCTAssertFalse(overlap.canResumeTracking)
        var crossed = first
        crossed.skippedRanges = [TrackingGap(start: 0.5, end: 1.5, reason: .weakTrack)]
        XCTAssertFalse(crossed.canResumeTracking)
        var mismatch = segment(4, 6, [cycle(4)])
        mismatch.cycles?[0].end = 5.5
        let failedSeed = MotionReview(start: 4, end: 4, completions: [], visibleSamples: 0,
                                      samples: 0, interrupted: true, stopReason: .weakTrack, requestedStart: 4)
        for invalid in [mismatch, failedSeed, segment(4, 6, [cycle(3.5)]), segment(4, 6, [cycle(5.25)]),
                        segment(4.25, 6, []), segment(4, 6, [], limit: 7), segment(4, 6, [], stop: .inconsistentArms)] {
            XCTAssertNil(first.continuing(with: invalid, selection: request))
        }
        let cut = segment(4, 6, [cycle(4)], stop: .frameGap)
        let partial = try XCTUnwrap(first.continuing(with: cut, selection: request))
        XCTAssertEqual(partial.completions, [1, 5])
        XCTAssertEqual(partial.stopReason, .frameGap)
        XCTAssertFalse(partial.canResumeTracking)
    }
}
