import XCTest
@testable import Fitness

final class PoseAssociationTests: XCTestCase {
    func testFarKneeMissingDuringTheBendCannotContradictTheVisibleReturn() {
        func review(missingAt index: Int?, farKneeBent: Bool = false) -> MotionReview {
            var track = BilateralMovementTrack()
            for i in 0..<24 {
                let angle = (8...12).contains(i) ? 85.0 : 165.0
                let farAngle = farKneeBent && i == 8 ? 90.0 : 165.0
                track.add(left: .init(angle: angle, score: 0.9), right: i == index ? nil : .init(angle: farAngle, score: 0.8), at: Double(i)/8)
            }
            return track.review(start: 0, end: 2.875, samples: 24, stop: nil, processingSeconds: 0, usesKnee: true)
        }
        XCTAssertEqual(review(missingAt: nil).stopReason, .inconsistentLegs)
        XCTAssertEqual(review(missingAt: 20).stopReason, .inconsistentLegs)
        XCTAssertEqual(review(missingAt: 9).stopReason, .inconsistentLegs)
        XCTAssertEqual(review(missingAt: 9, farKneeBent: true).completions.count, 1)
    }
    private func pairedReview(left: Set<Int>, right: Set<Int>, missingRight: Set<Int> = [],
                              knees: Bool = true, stop: TrackingStop? = nil) -> MotionReview {
        var track = BilateralMovementTrack()
        for i in 0..<32 {
            let lhs = LimbSample(angle: left.contains(i) ? 85 : 165, score: 0.9)
            let rhs = LimbSample(angle: right.contains(i) ? 85 : 165, score: 0.8)
            track.add(left: lhs, right: missingRight.contains(i) ? nil : rhs, at: Double(i) / 8)
        }
        return track.review(start: 0, end: 31.0 / 8, samples: 32, stop: stop, processingSeconds: 0,
                            usesKnee: knees)
    }

    func testEqualKneeTotalsFromDifferentReturnsCannotPrefillASet() throws {
        let result = pairedReview(left: [4, 5, 6], right: [15, 16, 17])
        let saved = try JSONDecoder().decode(MotionReview.self, from: JSONEncoder().encode(result))
        XCTAssertEqual(saved.stopReason, .inconsistentLegs)
        XCTAssertTrue(saved.interrupted)
        XCTAssertTrue(saved.completions.isEmpty)
        XCTAssertEqual(saved.cycles, [])
        XCTAssertTrue(saved.needsCountCheck)
        XCTAssertEqual(saved.reviewLink.time, 0)
        XCTAssertNil(saved.comparableTempo(confirmed: nil))
        XCTAssertFalse(saved.canResumeTracking)
        for station in [GymStation.rack, .legPress] {
            var clip = TrainingClip(station: station.rawValue, workoutID: UUID(), review: saved)
            XCTAssertNil(clip.suggestedCount)
            XCTAssertEqual(WorkoutVideoReport.phase(for: clip, running: nil, queued: false, failed: false), .check)
            clip.confirmedRepetitions = 2
            XCTAssertEqual(WorkoutVideoReport.phase(for: clip, running: nil, queued: false, failed: false), .complete)
            XCTAssertEqual(clip.confirmedRepetitions, 2)
        }
    }

    func testEachKneeReturnMustOverlapItsPartnerEvenAfterALateOcclusion() {
        let left: Set<Int> = [4, 5, 6, 12, 13, 14]
        let aligned = pairedReview(left: left, right: [5, 6, 7, 11, 12, 13])
        XCTAssertNil(aligned.stopReason)
        XCTAssertEqual(aligned.completions, [0.875, 1.875])
        // The second right cycle starts exactly when the left one ends.
        let boundary = pairedReview(left: left, right: [4, 5, 6, 16, 17, 18])
        XCTAssertEqual(boundary.stopReason, .inconsistentLegs)
        let disjoint = pairedReview(left: left, right: [4, 5, 6, 20, 21, 22], missingRight: [25, 26, 27, 28])
        XCTAssertEqual(disjoint.stopReason, .inconsistentLegs)
        XCTAssertTrue(disjoint.completions.isEmpty)
    }

    func testBilateralTimingConflictPreservesAnEarlierTrackingStop() {
        for knees in [true, false] {
            let stop = pairedReview(left: [4, 5, 6], right: [15, 16, 17], knees: knees, stop: .weakTrack)
            XCTAssertEqual(stop.stopReason, .weakTrack)
            XCTAssertTrue(stop.completions.isEmpty)
        }
    }

    func testDisjointArmsDoNotOfferToRecordAnySupportedTwoArmMovement() throws {
        let arms = pairedReview(left: [4, 5, 6], right: [15, 16, 17], knees: false)
        let saved = try JSONDecoder().decode(MotionReview.self, from: JSONEncoder().encode(arms))
        XCTAssertEqual(saved.stopReason, .inconsistentArms)
        XCTAssertTrue(saved.stopReason?.guidance.contains("时间") == true)
        XCTAssertTrue(saved.needsCountCheck)
        XCTAssertFalse(saved.canResumeTracking)
        XCTAssertEqual(saved.reviewLink.time, 0)
        for station in [GymStation.bench, .cable, .pushup] {
            var clip = TrainingClip(station: station.rawValue, workoutID: UUID(), review: saved)
            XCTAssertNil(clip.suggestedCount)
            XCTAssertEqual(WorkoutVideoReport.phase(for: clip, running: nil, queued: false, failed: false), .check)
            clip.confirmedRepetitions = 1
            XCTAssertEqual(WorkoutVideoReport.phase(for: clip, running: nil, queued: false, failed: false), .complete)
            XCTAssertNil(clip.suggestedCount)
        }
    }

    func testTrackingCannotBridgeMissingFramesOrAnExtendedFreeze() {
        XCTAssertEqual(FrameContinuity.check(previous: 2, requested: 2.125, actual: 2), .repeated)
        XCTAssertEqual(FrameContinuity.check(previous: 2, requested: 2.25, actual: 2.255), .advance)
        XCTAssertEqual(FrameContinuity.check(previous: 2, requested: 2.125, actual: 2.5), .gap)
        XCTAssertEqual(FrameContinuity.check(previous: 2, requested: 2.375, actual: 2), .gap)
        XCTAssertEqual(FrameContinuity.check(previous: 2, requested: 2.125, actual: .nan), .gap)
    }

    func testReviewLinkOpensWholeClipForConflictingCountsAndLastConfirmedPositionForInterruption() {
        var review = MotionReview(start: 4, end: 8, completions: [], visibleSamples: 32,
                                  samples: 32, interrupted: true)
        for reason in [TrackingStop.inconsistentLegs, .inconsistentArms] {
            review.stopReason = reason
            XCTAssertEqual(review.reviewLink.time, 0)
            XCTAssertEqual(review.reviewLink.label, "回看整组核对次数")
        }
        review.stopReason = .frameGap
        XCTAssertEqual(review.reviewLink.time, 7)
        let complete = MotionReview(start: 4, end: 8, completions: [], visibleSamples: 32,
                                    samples: 32, interrupted: false)
        XCTAssertEqual(complete.reviewLink.time, 4)
    }

    func testBenchArmSelectionUsesCoverageWithoutCombiningOrMaximizingCounts() {
        var near = JointCycleTrack(), far = JointCycleTrack()
        for (i, angle) in [160.0, 90, 90, 165, 160, 160].enumerated() {
            near.add(.init(angle: angle, score: i == 0 ? 0.40 : 0.55), at: Double(i)/4)
            far.add(i == 1 ? nil : .init(angle: angle, score: 0.65), at: Double(i)/4)
        }
        XCTAssertTrue(near.preferred(over: far))
        XCTAssertEqual(near.cycles.count, 1)
        XCTAssertTrue(far.cycles.isEmpty)
        var still = JointCycleTrack()
        for i in 0..<6 { still.add(.init(angle: 160, score: 0.8), at: Double(i)/4) }
        XCTAssertTrue(still.preferred(over: near))
        XCTAssertTrue(still.cycles.isEmpty)
    }

    func testShortOcclusionInAnOtherwiseClearSetMarksTheCountAsPartial() {
        var arm = JointCycleTrack()
        for i in 0..<40 { arm.add((8...10).contains(i) ? nil : .init(angle: 160, score: 0.8), at: Double(i)/8) }
        var result = MotionReview(start: 0, end: 5, completions: [2.0], visibleSamples: arm.visible,
                                  samples: 40, interrupted: false, longestJointGap: arm.longestGap)
        XCTAssertEqual(arm.longestGap, 0.375)
        XCTAssertTrue(result.needsCoverageReview)
        XCTAssertEqual(result.headline, "可见片段确认 1 次，整组待核对")
        result.longestJointGap = nil
        XCTAssertFalse(result.needsCoverageReview)
    }

    func testReportSeeksToLongestGapOnTheSideUsedForCounting() throws {
        var track = BilateralMovementTrack()
        let observed = LimbSample(angle: 160, score: 0.8)
        let start = 3.0
        for index in 0..<80 {
            let missing = (16...18).contains(index) || (40...45).contains(index)
            track.add(left: missing ? nil : observed, right: index < 60 ? nil : observed,
                      at: start + Double(index) / 8)
        }
        let review = track.review(start: start, end: start + 79.0 / 8, samples: 80,
                                  stop: nil, processingSeconds: 1)
        let restored = try JSONDecoder().decode(MotionReview.self, from: JSONEncoder().encode(review))
        XCTAssertEqual(restored.jointGapRange, 7.875...8.625)
        XCTAssertEqual(restored.reviewLink.label, "回看关节不清处")
        XCTAssertEqual(restored.reviewLink.time, 6.875)
        var older = restored
        older.longestJointGapStart = nil
        let legacy = try JSONDecoder().decode(MotionReview.self, from: JSONEncoder().encode(older))
        XCTAssertNil(legacy.jointGapRange)
        XCTAssertEqual(legacy.reviewLink.time, start)
        let stopped = track.review(start: start, end: 12, samples: 80, stop: .uncertainMatch, processingSeconds: 1)
        XCTAssertNil(stopped.jointGapRange)
        XCTAssertEqual(stopped.reviewLink.time, 11)
    }

    func testReportDistinguishesRepetitionsAfterALateStart() {
        let partial = MotionReview(start: 3, end: 8, completions: [6], visibleSamples: 40,
                                   samples: 40, interrupted: false)
        XCTAssertTrue(partial.startsMidClip)
        XCTAssertEqual(partial.headline, "选定起点之后识别到 1 次，片头待核对")
        let complete = MotionReview(start: 0.125, end: 5, completions: [3], visibleSamples: 40,
                                    samples: 40, interrupted: false)
        XCTAssertFalse(complete.startsMidClip)
        XCTAssertEqual(complete.headline, "所选片段识别到 1 次完整往返")
    }

    func testMissingElbowCanPreserveAnObservedHoldButCannotSupplyAMissingTransition() {
        func count(_ angles: [Double?]) -> Int {
            var track = JointCycleTrack()
            for (i, angle) in angles.enumerated() {
                track.add(angle.map { LimbSample(angle: $0, score: 0.8) }, at: Double(i)/8)
            }
            return track.cycles.count
        }
        XCTAssertEqual(count([165, 95, nil, 85, 165]), 1)
        XCTAssertEqual(count([165, 95, nil, 165]), 0)
        XCTAssertEqual(count([165, 95, nil, nil, 85, 165]), 0)
    }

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

    func testBendFrameRequiresAVisibleStableBendAndSurvivesEndRefinement() throws {
        let points = [CGPoint(x: 0.2, y: 0.5), CGPoint(x: 0.5, y: 0.5), CGPoint(x: 0.5, y: 0.7)]
        func cycle(_ angles: [Double], weakAt: Int? = nil) throws -> ObservedCycle {
            var track = JointCycleTrack()
            for (i, angle) in angles.enumerated() {
                track.add(LimbSample(angle: angle, score: i == weakAt ? 0.36 : 0.9, points: points), at: Double(i)/8)
            }
            return try XCTUnwrap(track.cycles.first)
        }
        let series: [Double] = [160, 120, 96, 90, 88, 123, 152, 165]
        let good = try cycle(series)
        let frame = try XCTUnwrap(good.bendFrame)
        XCTAssertEqual(frame.angle, 90)
        XCTAssertEqual(frame.time, 0.375)
        XCTAssertEqual(frame.points, points)
        XCTAssertEqual(good.end, 0.875)
        XCTAssertNil(try cycle(series, weakAt: 3).bendFrame)
        XCTAssertNil(try cycle([165, 96, 56, 94, 155]).bendFrame)
    }

    func testComparisonRequiresCompleteEvidenceFromAnUninterruptedSet() throws {
        func cycle(_ start: Double, _ angle: Double) -> ObservedCycle {
            let frame = BendFrame(time: start + 0.5, angle: angle,
                                  points: [CGPoint(x: 0.2, y: 0.5), CGPoint(x: 0.5, y: 0.5), CGPoint(x: 0.5, y: 0.7)])
            return ObservedCycle(start: start, bent: start + 0.25, end: start + 1, bendFrame: frame)
        }
        func review(_ cycles: [ObservedCycle], interrupted: Bool = false) -> MotionReview {
            MotionReview(start: 0, end: 5, completions: cycles.map(\.end), visibleSamples: 39, samples: 40,
                         interrupted: interrupted, cycles: cycles)
        }
        let a = cycle(0, 98), b = cycle(2, 77)
        XCTAssertEqual(review([a,b]).bendHighlights.map(\.index), [0,1])
        XCTAssertEqual(review([a,cycle(2, 94)]).bendHighlights.map(\.index), [0])
        XCTAssertTrue(review([a,b], interrupted: true).bendHighlights.isEmpty)
        var partial = review([a,b])
        partial.longestJointGap = 0.5
        XCTAssertTrue(partial.bendHighlights.isEmpty)
        let legacy = try JSONDecoder().decode(ObservedCycle.self, from: Data(#"{"start":4,"bent":4.5,"end":5}"#.utf8))
        XCTAssertEqual(review([a,b,legacy]).bendHighlights.map(\.index), [0])
        XCTAssertTrue(review([legacy]).bendHighlights.isEmpty)
    }

    private func frame(_ centers: [Double], width: Double = 0.06) -> PoseAssociation {
        PoseAssociation(torsos: centers.map { TorsoLocation(center: CGPoint(x: $0, y: 0.5), span: 0.25) },
                        boxes: centers.map { CGRect(x: $0 - width / 2, y: 0.4, width: width, height: 0.2) })
    }

    func testPreviewNumbersAreSpatialButQueueTracksTheSelectedTorso() throws {
        let preview = frame([0.76, 0.21, 0.51])
        XCTAssertEqual(preview.previewOrder, [1, 2, 0])
        let left = try XCTUnwrap(preview.previewOrder.first)
        let saved = ClipAnalysisSelection(requestedTime: 0, frameTime: 0, torso: preview.torsos[left])
        let reread = frame([0.51, 0.76, 0.21])
        XCTAssertEqual(saved.selectedPerson(at: 0, in: reread), 2)
        let crowded = frame([0.76, 0.21, 0.22], width: 0.12)
        XCTAssertEqual(crowded.previewOrder.filter { crowded.isDistinct($0) }, [0])
        XCTAssertNil(saved.selectedPerson(at: 0, in: crowded))
    }

    func testSavedSelectionMatchesOnlyTheSameFrameAndDistinctTorso() {
        let original = frame([0.40, 0.75])
        let selection = ClipAnalysisSelection(requestedTime: 0.5, frameTime: 0.53, torso: original.torsos[0])
        XCTAssertEqual(selection.selectedPerson(at: 0.53, in: frame([0.75, 0.405])), 1)
        XCTAssertNil(selection.selectedPerson(at: 0.55, in: original))
        XCTAssertNil(selection.selectedPerson(at: 0.53, in: frame([0.45, 0.75])))
        XCTAssertNil(selection.selectedPerson(at: 0.53, in: frame([0.40, 0.41])))
        XCTAssertNil(selection.selectedPerson(at: 0.53, in: frame([0.40, 0.43], width: 0.12)))
    }

    func testDoesNotFollowRemainingPersonWhenTwoCouldBeThePredecessor() {
        let old = frame([0.40, 0.56])
        let next = frame([0.48])
        XCTAssertNil(old.successor(of: 0, in: next, tracked: next.boxes[0]))
    }

    private func lanes(_ positions: [(x: Double, span: Double)]) -> PoseAssociation {
        PoseAssociation(torsos: positions.map { TorsoLocation(center: CGPoint(x: $0.x, y: 0.5), span: $0.span) },
                        boxes: positions.map { CGRect(x: $0.x - 0.25 * $0.span, y: 0.5 - 0.65 * $0.span,
                                                     width: 0.5 * $0.span, height: 1.3 * $0.span) })
    }

    func testOcclusionAndSeparationRejectASecondMatchVisibleOnlyFromTheLargerTorso() {
        // Both people can reach x=0.46 in one sample. Looking back from the
        // smaller detection alone misses the second person's 0.09 displacement.
        let lone = lanes([(0.46, 0.16)])
        for index in [0, 1] {
            let pair = index == 0 ? lanes([(0.40, 0.16), (0.55, 0.22)]) : lanes([(0.55, 0.22), (0.40, 0.16)])
            XCTAssertTrue(pair.isDistinct(index))
            XCTAssertNil(pair.successor(of: index, in: lone, tracked: lone.boxes[0]))
            XCTAssertNil(lone.successor(of: 0, in: pair, tracked: pair.boxes[index]))
        }
    }

    func testOneWayMotionAloneCannotAuthorizeTracking() {
        let near = lanes([(0.55, 0.22)])
        let far = lanes([(0.46, 0.16)])
        XCTAssertNil(near.successor(of: 0, in: far, tracked: far.boxes[0]))
        XCTAssertNil(far.successor(of: 0, in: near, tracked: near.boxes[0]))
    }

    func testDistinctParallelMotionKeepsEachPersonDespiteReorderedDetections() {
        let first = lanes([(0.40, 0.16), (0.55, 0.22)])
        let next = lanes([(0.58, 0.22), (0.43, 0.16)])
        XCTAssertEqual(first.successor(of: 0, in: next, tracked: next.boxes[1]), 1)
        XCTAssertEqual(first.successor(of: 1, in: next, tracked: next.boxes[0]), 0)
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
        // Sample at the recorder's 8 Hz. Preserve the rest and the original 2/4/7 s landmarks.
        for frame in 0...56 {
            let time = Double(frame) / 8
            let angle: Double
            switch frame {
            case 0...16: angle = 160
            case 17...31: angle = 130
            case 32...39: angle = 90
            case 40...47: angle = 82
            case 48...55: angle = 110
            default: angle = 155
            }
            _ = movement.add(angle: angle, at: time)
        }
        let cycle = try XCTUnwrap(movement.lastCompletion)
        XCTAssertEqual(cycle, ObservedCycle(start: 2, bent: 4, end: 7))
        let report = MotionReview(start: 0, end: 7, completions: [7], visibleSamples: 57,
                                  samples: 57, interrupted: false, cycles: [cycle])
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
