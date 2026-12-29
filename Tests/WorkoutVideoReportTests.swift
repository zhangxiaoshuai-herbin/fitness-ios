import XCTest
@testable import Fitness

final class WorkoutVideoReportTests: XCTestCase {
    private func twoRepetitions(start: Double = 0, secondEnd: Double = 5, secondAngle: Double = 70) -> MotionReview {
        let points = [CGPoint(x: 0.3, y: 0.2), CGPoint(x: 0.4, y: 0.5), CGPoint(x: 0.7, y: 0.4)]
        let cycles = [
            ObservedCycle(start: 0.5, bent: 1, end: 2, bendFrame: BendFrame(time: 1.25, angle: 90, points: points)),
            ObservedCycle(start: 3, bent: 4, end: secondEnd, bendFrame: BendFrame(time: 4.25, angle: secondAngle, points: points))
        ]
        return MotionReview(start: start, end: 6, completions: [2, secondEnd], visibleSamples: 48,
                            samples: 48, interrupted: false, cycles: cycles)
    }

    private func reportItem(_ clip: TrainingClip, sets: [SetRecord] = []) -> WorkoutVideoReport.Item {
        let phase = WorkoutVideoReport.phase(for: clip, running: nil, queued: false, failed: false)
        return .init(clip: clip, number: 1, phase: phase, sets: sets)
    }

    private func moment(_ workout: UUID, _ number: Int, _ station: GymStation = .rack,
                        _ issue: SideViewCue.Issue? = .hipsFirst, index: Int = 0) -> WorkoutVideoReport.Item {
        var clip = TrainingClip(station: station.rawValue, workoutID: workout, review: twoRepetitions())
        if let issue {
            clip.review?.sideViewCue = SideViewCue(issue: issue, index: index, time: index == 0 ? 1.5 : 4.5)
        }
        return .init(clip: clip, number: number, phase: .complete, sets: [])
    }

    func testFocusFindsRepeatedIssueEvenOutsideVisibleRowsAndKeepsVideoNumbers() throws {
        let workout = UUID()
        let first = moment(workout, 1)
        let third = moment(workout, 3, index: 1)
        let other = moment(workout, 5, .airSquat)
        let selfReview = moment(workout, 6, .rack, nil)
        let items = [selfReview, other, first, third, moment(workout, 2), moment(UUID(), 4)]
        let report = WorkoutVideoReport(items: items, unsaved: 2)
        let focus = try XCTUnwrap(WorkoutCoachFocus(report: report, workout: workout))
        XCTAssertEqual(focus.count, 3)
        XCTAssertEqual(focus.latest.id, third.id)
        XCTAssertEqual(focus.latest.cue.exercise, "杠铃背蹲")
        XCTAssertEqual(focus.latest.label, "第 3 段 · 第 2 次")
        XCTAssertEqual(focus.latest.cue.time, 4.5)
        XCTAssertEqual(focus.first?.id, first.id)
        XCTAssertEqual(focus.first?.cue.time, 1.5)
        XCTAssertTrue(focus.shows(third.id))
        XCTAssertFalse(focus.shows(other.id))
        XCTAssertFalse(focus.shows(items[4].id))
        XCTAssertEqual(report.reviewQueue.count, 6)
        let one = WorkoutVideoReport(items: [first], unsaved: 0)
        XCTAssertNil(WorkoutCoachFocus(report: one, workout: workout))
    }

    func testFocusRejectsStaleAndDisputedEvidenceAndNeverPromotesComparisons() throws {
        let workout = UUID()
        let valid = moment(workout, 2)
        let comparison = moment(workout, 1, .airSquat, nil)
        func focus(_ item: WorkoutVideoReport.Item) -> WorkoutCoachFocus? {
            WorkoutCoachFocus(report: .init(items: [comparison, item], unsaved: 0), workout: workout)
        }
        XCTAssertEqual(focus(valid)?.count, 1)
        XCTAssertNil(focus(valid)?.first)
        for phase in [WorkoutVideoReport.Phase.check, .queued, .running, .failed, .paused, .choose, .playback] {
            XCTAssertNil(focus(.init(clip: valid.clip, number: 2, phase: phase)))
        }
        var clip = valid.clip
        clip.confirmedRepetitions = 1
        XCTAssertNil(focus(.init(clip: clip, number: 2, phase: .complete)))
        clip.confirmedRepetitions = 2
        let linked = SetRecord(exercise: "杠铃背蹲", reps: 3, kilograms: 20, videoClipID: clip.id)
        XCTAssertNil(focus(.init(clip: clip, number: 2, phase: .complete, sets: [linked])))
        clip.review?.stopReason = .uncertainMatch
        XCTAssertNil(focus(.init(clip: clip, number: 2, phase: .complete)))
        XCTAssertNil(focus(moment(workout, 2, .pushup, nil)))
        XCTAssertNil(focus(moment(workout, 2, .bench)))
        XCTAssertNil(focus(moment(workout, 2, .rack, .hipsLow)))
        XCTAssertNil(focus(moment(UUID(), 2)))
        XCTAssertNil(focus(moment(workout, 1)))
        XCTAssertNil(focus(.init(clip: comparison.clip, number: 2, phase: .complete)))
    }

    func testFocusDoesNotCombineOppositeCuesOrDifferentSquatTemplates() throws {
        let workout = UUID()
        let latest = moment(workout, 5, .pushup, .hipsLow)
        let before = [moment(workout, 1, .pushup, .hipsHigh), moment(workout, 2, .pushup, .hipsHigh),
                      moment(workout, 3, .rack), moment(workout, 4, .airSquat)]
        let newer = WorkoutVideoReport(items: [latest] + before, unsaved: 0)
        let focus = try XCTUnwrap(WorkoutCoachFocus(report: newer, workout: workout))
        XCTAssertEqual(focus.count, 1)
        XCTAssertEqual(focus.latest.issue, .hipsLow)
        XCTAssertEqual(focus.latest.cue.exercise, "俯卧撑")
        XCTAssertTrue(focus.latest.cue.next.contains("收紧"))
        let reloaded = WorkoutVideoReport(items: before, unsaved: 0)
        XCTAssertEqual(WorkoutCoachFocus(report: reloaded, workout: workout)?.latest.issue, .hipsHigh)
    }

    func testCoachPrioritizesTheVisibleIssueAndHonorsEveryCountChange() throws {
        var clip = TrainingClip(station: GymStation.rack.rawValue, workoutID: UUID(), review: twoRepetitions())
        XCTAssertEqual(RepCoaching(item: reportItem(clip))?.time, 1.25)
        clip.review?.sideViewCue = SideViewCue(issue: .hipsFirst, index: 1, time: 4.5)
        let cue = try XCTUnwrap(RepCoaching(item: reportItem(clip)))
        XCTAssertEqual(cue.time, 4.5)
        XCTAssertTrue(cue.observation.contains("第 2 次"))
        XCTAssertTrue(cue.next.contains("杠"))
        clip.confirmedRepetitions = 1
        XCTAssertNil(RepCoaching(item: reportItem(clip)))
        clip.confirmedRepetitions = 2
        let linked = SetRecord(exercise: "杠铃背蹲", reps: 3, kilograms: nil, videoClipID: clip.id)
        XCTAssertNil(RepCoaching(item: reportItem(clip, sets: [linked])))
        XCTAssertNotNil(RepCoaching(item: reportItem(clip)))
        for phase in [WorkoutVideoReport.Phase.running, .queued, .paused, .failed, .check] {
            XCTAssertNil(RepCoaching(item: .init(clip: clip, number: 1, phase: phase)))
        }
        clip.review?.requestedEnd = 7
        XCTAssertNil(RepCoaching(item: reportItem(clip)))
        clip.review?.requestedEnd = nil
        clip.review?.stopReason = .uncertainMatch
        XCTAssertNil(RepCoaching(item: reportItem(clip)))
    }

    func testCoachRejectsIncompatibleClaimsAndMisplacedTimestamps() {
        var clip = TrainingClip(station: GymStation.airSquat.rawValue, review: twoRepetitions())
        for time in [0.5, 1, 1.25, 2, 4.75] {
            clip.review?.sideViewCue = SideViewCue(issue: .hipsFirst, index: 0, time: time)
            XCTAssertNil(RepCoaching(item: reportItem(clip)))
        }
        clip.review?.sideViewCue = SideViewCue(issue: .hipsFirst, index: 0, time: 1.5)
        XCTAssertTrue(RepCoaching(item: reportItem(clip))?.next.contains("胸口") == true)
        clip.review?.sideViewCue = SideViewCue(issue: .hipsLow, index: 0, time: 1.5)
        XCTAssertNil(RepCoaching(item: reportItem(clip)))
        let press = TrainingClip(station: GymStation.pushup.rawValue, review: clip.review)
        XCTAssertEqual(RepCoaching(item: reportItem(press))?.time, 1.5)
        let bench = TrainingClip(station: GymStation.bench.rawValue, review: clip.review)
        XCTAssertNil(RepCoaching(item: reportItem(bench)))
    }

    func testComparableRepetitionsOnlySuggestASelfCheck() throws {
        let points = [CGPoint(x: 0.3, y: 0.2), CGPoint(x: 0.4, y: 0.5), CGPoint(x: 0.7, y: 0.4)]
        let cycles = [
            ObservedCycle(start: 0.5, bent: 1, end: 2, bendFrame: BendFrame(time: 1.25, angle: 90, points: points)),
            ObservedCycle(start: 3, bent: 4, end: 4.5, bendFrame: BendFrame(time: 4.25, angle: 87, points: points))
        ]
        let motion = MotionReview(start: 0, end: 5, completions: [2, 4.5], visibleSamples: 40,
                                  samples: 40, interrupted: false, cycles: cycles)
        var clip = TrainingClip(station: GymStation.pushup.rawValue, review: motion)
        let cue = try XCTUnwrap(RepCoaching(item: reportItem(clip)))
        XCTAssertTrue(cue.selfCheck)
        XCTAssertTrue(cue.guidance.contains("自查"))
        XCTAssertTrue(cue.observation.contains("3°"))
        XCTAssertEqual(cue.time, 4.25)
        clip.review?.cycles?[0].bendFrame?.requestedTime = 3
        XCTAssertNil(RepCoaching(item: reportItem(clip)))
    }

    func testHalfSecondCanPromptAReplayButCannotOverrideAPostureCue() throws {
        var clip = TrainingClip(station: GymStation.rack.rawValue, review: twoRepetitions())
        XCTAssertTrue(try XCTUnwrap(RepCoaching(item: reportItem(clip))).observation.contains("屈膝"))
        clip.review = twoRepetitions(secondAngle: 89)
        let cue = try XCTUnwrap(RepCoaching(item: reportItem(clip)))
        XCTAssertTrue(cue.selfCheck)
        XCTAssertEqual(cue.observation, "平均每隔约 3 秒回位一次，含中间休息。")
        XCTAssertEqual(cue.time, 4.25)
        clip.review?.sideViewCue = SideViewCue(issue: .hipsFirst, index: 0, time: 1.5)
        let posture = try XCTUnwrap(RepCoaching(item: reportItem(clip)))
        XCTAssertFalse(posture.selfCheck)
        XCTAssertTrue(posture.observation.contains("臀部先抬"))
        XCTAssertEqual(posture.time, 1.5)
    }

    func testCoachMayCompareDurationButNeverInventAPostureIssue() {
        var clip = TrainingClip(station: GymStation.airSquat.rawValue, review: twoRepetitions())
        clip.review?.cycles?[0].bendFrame = nil
        XCTAssertNil(RepCoaching(item: reportItem(clip)))
        clip.review = twoRepetitions(secondEnd: 5.5)
        clip.review?.cycles?[0].bendFrame = nil
        XCTAssertTrue(RepCoaching(item: reportItem(clip))?.observation.contains("慢了") == true)
        clip.review?.cycles?[1].bendFrame = nil
        XCTAssertNil(RepCoaching(item: reportItem(clip)))
    }

    func testReplayUsesOneEntryForTwoFramesAndKeepsTheSingleStillFallback() throws {
        var clip = TrainingClip(station: GymStation.rack.rawValue, workoutID: UUID(), review: twoRepetitions())
        let full = try XCTUnwrap(reportItem(clip).replay)
        XCTAssertNotNil(full.tempo)
        XCTAssertNotNil(full.comparison?.first.frame)
        XCTAssertNotNil(full.comparison?.second.frame)
        XCTAssertFalse(full.showsBends)
        clip.review?.cycles?[1].bendFrame = nil
        let partial = try XCTUnwrap(reportItem(clip).replay)
        XCTAssertNotNil(partial.comparison)
        XCTAssertNil(partial.comparison?.second.frame)
        XCTAssertTrue(partial.showsBends)
        clip.review?.cycles?[0].bendFrame = nil
        XCTAssertEqual(reportItem(clip).replay?.showsBends, false)
    }

    func testManualConfirmationCannotPromoteAnExcerptOrUncertainMotionToAFullComparison() {
        var clip = TrainingClip(station: GymStation.rack.rawValue, workoutID: UUID(), review: twoRepetitions(start: 0.25))
        // A delayed first decoded frame is different from selecting the second quarter-second tick.
        XCTAssertNotNil(reportItem(clip).replay?.comparison)
        clip.review?.requestedStart = 0.25
        XCTAssertEqual(reportItem(clip).phase, .check)
        XCTAssertNil(reportItem(clip).suggestedCount)
        XCTAssertEqual(reportItem(clip).reviewTarget?.time, 0)
        XCTAssertEqual(reportItem(clip).replay?.isExcerpt, true)
        XCTAssertNil(reportItem(clip).replay?.comparison)
        clip.confirmedRepetitions = 2
        XCTAssertEqual(reportItem(clip).phase, .complete)
        XCTAssertNotNil(reportItem(clip).replay?.tempo)
        XCTAssertNil(reportItem(clip).replay?.comparison)
        clip.review = twoRepetitions()
        clip.review?.requestedEnd = 6.125
        XCTAssertNotNil(reportItem(clip).replay?.tempo)
        XCTAssertNil(reportItem(clip).replay?.comparison)
        clip.review = twoRepetitions()
        clip.review?.longestJointGap = 0.5
        XCTAssertNil(reportItem(clip).replay)
        clip.review = twoRepetitions()
        clip.review?.stopReason = .uncertainMatch
        XCTAssertNil(reportItem(clip).replay)
    }

    func testLegPressAndReanalysisNeverOfferUnverifiedOrStaleComparisons() {
        var clip = TrainingClip(station: GymStation.legPress.rawValue, workoutID: UUID(), review: twoRepetitions())
        XCTAssertNil(reportItem(clip).replay)
        clip.confirmedRepetitions = 2
        XCTAssertNotNil(reportItem(clip).replay?.comparison)
        for phase in [WorkoutVideoReport.Phase.running, .queued, .paused, .failed] {
            let item = WorkoutVideoReport.Item(clip: clip, number: 1, phase: phase, sets: [])
            XCTAssertNil(item.currentReview)
            XCTAssertNil(item.replay)
            XCTAssertNil(item.reviewTarget)
        }
        clip.pendingAnalysis = ClipAnalysisSelection(requestedTime: 0, frameTime: 0,
            torso: TorsoLocation(center: .zero, span: 0.1))
        XCTAssertNil(reportItem(clip).replay)
        clip.pendingAnalysis = nil
        clip.analysisFailure = .choosePerson
        XCTAssertNil(reportItem(clip).replay)
        XCTAssertNotNil(clip.review)
    }

    func testOnlyASingleMatchingExerciseLinkCanValidateTheRecordedCount() throws {
        var clip = TrainingClip(station: GymStation.rack.rawValue, workoutID: UUID(), review: twoRepetitions())
        let exercise = try XCTUnwrap(clip.recordedExerciseName)
        let valid = SetRecord(exercise: exercise, reps: 2, kilograms: nil, videoClipID: clip.id)
        let wrongName = SetRecord(exercise: "杠铃卧推", reps: 2, kilograms: nil, videoClipID: clip.id)
        let timed = SetRecord(exercise: exercise, reps: 2, kilograms: nil, timed: true, videoClipID: clip.id)
        let other = SetRecord(exercise: exercise, reps: 9, kilograms: nil, videoClipID: UUID())
        for sets in [[wrongName], [timed], [valid, valid], [valid, wrongName]] {
            let item = reportItem(clip, sets: sets)
            XCTAssertEqual(item.accounting, .invalidLink)
            XCTAssertNil(item.replay)
            XCTAssertNil(item.suggestedCount)
            XCTAssertNil(FitnessStore.VideoSetContext(clip: clip, sets: sets))
        }
        XCTAssertNotNil(reportItem(clip, sets: [valid, other]).replay?.comparison)
        clip.confirmedRepetitions = 3
        XCTAssertNil(reportItem(clip, sets: [valid]).replay)
        clip.confirmedRepetitions = 0
        XCTAssertNil(reportItem(clip).replay)
    }

    func testPrefilledCountCannotBeSavedAfterAReanalysisOrAChangedLink() throws {
        let snapshot = TrainingClip(station: GymStation.rack.rawValue, workoutID: UUID(), review: twoRepetitions())
        let suggestion = try XCTUnwrap(reportItem(snapshot).editorSuggestion)
        XCTAssertTrue(reportItem(snapshot).canSaveVerification(from: snapshot, prefilled: suggestion))
        let running = WorkoutVideoReport.Item(clip: snapshot, number: 1, phase: .running, sets: [])
        XCTAssertFalse(running.canSaveVerification(from: snapshot, prefilled: suggestion))
        let exercise = try XCTUnwrap(snapshot.recordedExerciseName)
        let set = SetRecord(exercise: exercise, reps: 2, kilograms: nil, videoClipID: snapshot.id)
        XCTAssertFalse(reportItem(snapshot, sets: [set]).canSaveVerification(from: snapshot, prefilled: suggestion))
        var current = snapshot
        current.review?.processingSeconds = 2
        XCTAssertEqual(reportItem(current).editorSuggestion, suggestion)
        XCTAssertFalse(reportItem(current).canSaveVerification(from: snapshot, prefilled: suggestion))
        XCTAssertTrue(reportItem(current).canSaveVerification(from: snapshot, prefilled: nil))
        current.workoutID = UUID()
        XCTAssertFalse(reportItem(current).canSaveVerification(from: snapshot, prefilled: nil))
    }

    func testRangeEdgesAndLegacyQueuePreserveFractionalFileEnd() throws {
        var range = ClipWindow(start: 2)
        XCTAssertEqual(range.lastTick(duration: 7.08), 7.25)
        XCTAssertEqual(range.lastStart(duration: 7.08), 5.75)
        range.setEnd(2, duration: 7.08)
        XCTAssertEqual(range.end, 3.25)
        XCTAssertEqual(range.lastStart(duration: 7.08), 2)
        XCTAssertEqual(range.limit(duration: 7.08, frameTime: 2.06), 3.25)
        XCTAssertNil(range.limit(duration: 3, frameTime: 2.06))
        XCTAssertNil(range.limit(duration: 7.08, frameTime: 2.5))
        range.setEnd(7, duration: 7.08)
        XCTAssertEqual(range.end, 7)
        range.setEnd(7.25, duration: 7.08)
        XCTAssertNil(range.end)
        XCTAssertEqual(range.limit(duration: 7.08, frameTime: 2.06), 7.08)
        XCTAssertNil(ClipWindow(start: 1, end: 1.5).limit(duration: 6, frameTime: 1))
        XCTAssertNil(ClipWindow(start: 1, end: .nan).limit(duration: 6, frameTime: 1))
        XCTAssertNil(ClipWindow(start: 1, end: 4).limit(duration: .infinity, frameTime: 1))
        let legacy = ClipAnalysisSelection(requestedTime: 1.75, frameTime: 1.77,
            torso: TorsoLocation(center: .zero, span: 0.1))
        let data = try JSONEncoder().encode(legacy)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("requestedEnd"))
        let restored = try JSONDecoder().decode(ClipAnalysisSelection.self, from: data)
        XCTAssertEqual(restored.window.limit(duration: 2.25, frameTime: 1.77), 2.25)
    }

    func testTrimmedTailNeedsConfirmationAndTrackingProblemsComeFirst() throws {
        var clip = TrainingClip(station: GymStation.rack.rawValue, workoutID: UUID())
        let review = MotionReview(start: 0, end: 3.9, completions: [3], visibleSamples: 32,
                                  samples: 32, interrupted: false, requestedStart: 0, requestedEnd: 4)
        clip.review = try JSONDecoder().decode(MotionReview.self, from: JSONEncoder().encode(review))
        XCTAssertEqual(WorkoutVideoReport.phase(for: clip, running: nil, queued: false, failed: false), .check)
        let item = WorkoutVideoReport.Item(clip: clip, number: 1, phase: .check)
        XCTAssertEqual(item.reviewTarget?.time, 3)
        XCTAssertEqual(item.reviewTarget?.label, "回看未分析的片尾")
        clip.review?.longestJointGap = 0.5
        clip.review?.longestJointGapStart = 1.5
        XCTAssertEqual(WorkoutVideoReport.Item(clip: clip, number: 1, phase: .check).reviewTarget?.time, 0.5)
        clip.confirmedRepetitions = 2
        XCTAssertEqual(WorkoutVideoReport.phase(for: clip, running: nil, queued: false, failed: false), .complete)
    }

    func testTimeEstimateIgnoresWarmupInvalidProgressAndLongPauses() {
        var pace = AnalysisPace()
        pace.record(0.1, at: 200)
        pace.record(0.2, at: 202)
        pace.record(0.3, at: 204)
        XCTAssertNil(pace.remaining(at: 204))
        pace.record(0.4, at: 206)
        XCTAssertEqual(pace.remaining(at: 206), 10)
        XCTAssertEqual(pace.estimate(at: 206), "本段约剩 10 秒")
        pace.record(.nan, at: 207)
        pace.record(0.1, at: 208)
        pace.record(0.5, at: 205)
        XCTAssertEqual(pace.fraction, 0.4)
        XCTAssertNil(pace.remaining(at: 218))
        pace.record(0.6, at: 250)
        XCTAssertNil(pace.remaining(at: 250))
        pace.record(1.01, at: 251)
        XCTAssertEqual(pace.fraction, 1)
        XCTAssertNil(pace.remaining(at: 251))
    }

    func testLegacyLegPressRetainsManualReviewAndNeverPrefillsAPartialOrFullCount() throws {
        // Older files had only the station name, with no camera angle or source.
        let id = UUID(), workout = UUID()
        let bytes = Data("""
            {"id":"\(id)","date":0,"station":"斜轨腿举机","workoutID":"\(workout)"}
            """.utf8)
        var clip = try JSONDecoder().decode(TrainingClip.self, from: bytes)
        func item() -> WorkoutVideoReport.Item {
            let phase = WorkoutVideoReport.phase(for: clip, running: nil, queued: false, failed: false)
            return .init(clip: clip, number: 1, phase: phase, sets: [])
        }
        XCTAssertEqual(clip.id, id)
        XCTAssertEqual(clip.workoutID, workout)
        XCTAssertNil(clip.source)
        XCTAssertEqual(clip.recordedExerciseName, "腿举")
        XCTAssertEqual(item().phase, .check)
        XCTAssertNil(item().reviewTarget)
        XCTAssertTrue(item().needsAction)
        XCTAssertNil(clip.pendingAnalysis)
        let review = MotionReview(start: 0, end: 5, completions: [4.6], visibleSamples: 40,
                                  samples: 40, interrupted: false)
        XCTAssertFalse(review.needsCountCheck)
        clip.review = review
        XCTAssertEqual(item().phase, .check)
        XCTAssertEqual(item().reviewTarget?.time, 0)
        XCTAssertEqual(clip.countingHeadline, "侧拍识别 1 次，待核对")
        XCTAssertNil(clip.suggestedCount)
        XCTAssertNil(item().suggestedCount)
        clip.review?.stopReason = .inconsistentLegs
        XCTAssertEqual(clip.countingHeadline, clip.review?.headline)
        XCTAssertEqual(item().phase, .check)
        XCTAssertNil(clip.suggestedCount)
        clip.review = review
        clip.confirmedRepetitions = 3
        XCTAssertEqual(item().phase, .complete)
        XCTAssertEqual(item().accounting, .notRecorded(confirmed: 3))
        XCTAssertEqual(clip.countingHeadline, review.headline)
        XCTAssertNil(clip.suggestedCount)
        let roundTrip = try JSONDecoder().decode(TrainingClip.self, from: JSONEncoder().encode(clip))
        XCTAssertEqual(roundTrip, clip)
    }

    func testPartialReviewsOfferTheRelevantReplayAndNeverCountAsComplete() {
        let workout = UUID()
        var clip = TrainingClip(station: GymStation.rack.rawValue, workoutID: workout)
        func item(_ clip: TrainingClip) -> WorkoutVideoReport.Item {
            let phase = WorkoutVideoReport.phase(for: clip, running: nil, queued: false, failed: false)
            return .init(clip: clip, number: 7, phase: phase)
        }
        XCTAssertEqual(item(clip).phase, .choose)
        clip.review = MotionReview(start: 3, end: 12, completions: [5], visibleSamples: 65, samples: 72, interrupted: false)
        XCTAssertEqual(item(clip).phase, .check)
        XCTAssertEqual(item(clip).reviewTarget?.time, 0)
        clip.review?.longestJointGap = 0.5
        clip.review?.longestJointGapStart = 8
        XCTAssertEqual(item(clip).reviewTarget?.time, 7)
        clip.review = MotionReview(start: 0, end: 6, completions: [3], visibleSamples: 45,
                                   samples: 48, interrupted: true, stopReason: .uncertainMatch)
        XCTAssertEqual(item(clip).reviewTarget?.time, 5)
        clip.confirmedRepetitions = 0
        XCTAssertEqual(item(clip).phase, .complete)
        XCTAssertNil(item(clip).reviewTarget)
        clip.analysisFailure = .choosePerson
        XCTAssertEqual(item(clip).phase, .failed)
        XCTAssertEqual(WorkoutVideoReport.phase(for: clip, running: clip.id, queued: false, failed: false), .running)
        XCTAssertEqual(WorkoutVideoReport.phase(for: clip, running: nil, queued: true, failed: false), .queued)
        let empty = MotionReview(start: 0, end: 5, completions: [], visibleSamples: 40, samples: 40, interrupted: false)
        XCTAssertTrue(empty.needsCountCheck)
    }

    @MainActor
    func testDraftSetSavesEditedValuesTogetherAndDoesNotDuplicateAfterReopening() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let state = folder.appending(path: "state.json")
        let store = FitnessStore(stateURL: state)
        let draft = try XCTUnwrap(store.openWorkout(TrainingSession(name: "腿日"), withinPlan: false))
        let file = folder.appending(path: "test.mov")
        try Data([1]).write(to: file)
        XCTAssertTrue(store.saveClip(file: file, station: GymStation.rack.rawValue, workoutID: draft.id))
        let id = try XCTUnwrap(store.clips.first?.id)
        XCTAssertTrue(store.saveReview(twoRepetitions(), for: id))
        let item = try XCTUnwrap(store.videoReportItem(for: id))
        let offer = try XCTUnwrap(store.draftVideoSet(for: item))
        XCTAssertEqual(offer.suggestion, 2)
        XCTAssertFalse(store.saveDraftVideoSet(offer, count: 0))
        XCTAssertFalse(store.saveDraftVideoSet(offer, count: 2, kilograms: .nan))
        XCTAssertNil(store.clips.first?.confirmedRepetitions)
        XCTAssertEqual(store.data.workoutDraft?.sets.count, 0)
        XCTAssertTrue(store.saveDraftVideoSet(offer, count: 4, kilograms: 22.5))
        XCTAssertFalse(store.saveDraftVideoSet(offer, count: 2))
        let reopened = FitnessStore(stateURL: state)
        let saved = try XCTUnwrap(reopened.videoReportItem(for: id))
        XCTAssertNil(reopened.draftVideoSet(for: saved))
        XCTAssertEqual(saved.clip.confirmedRepetitions, 4)
        XCTAssertEqual(saved.accounting, .recorded(reps: 4))
        XCTAssertEqual(saved.currentReview, item.currentReview)
        let log = try XCTUnwrap(reopened.finishWorkout(draft.id))
        XCTAssertEqual(log.sets.count, 1)
        XCTAssertEqual(log.sets.first?.kilograms, 22.5)
        XCTAssertEqual(log.sets.first?.videoClipID, id)
        XCTAssertFalse(reopened.saveDraftVideoSet(offer, count: 3))
    }

    @MainActor
    func testConsecutivePhoneSetsRequireTheDisplayedWeightAndSurviveFinishing() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let state = folder.appending(path: "state.json")
        let store = FitnessStore(stateURL: state)
        let draft = try XCTUnwrap(store.openWorkout(TrainingSession(name: "腿日"), withinPlan: false))
        @MainActor func capture() throws -> FitnessStore.DraftVideoSet {
            let file = folder.appending(path: UUID().uuidString + ".mov")
            try Data([1]).write(to: file)
            XCTAssertTrue(store.saveClip(file: file, station: GymStation.rack.rawValue, workoutID: draft.id))
            let id = try XCTUnwrap(store.clips.first?.id)
            XCTAssertTrue(store.saveReview(twoRepetitions(), for: id))
            return try XCTUnwrap(store.draftVideoSet(for: XCTUnwrap(store.videoReportItem(for: id))))
        }
        let first = try capture()
        XCTAssertTrue(store.saveDraftVideoSet(first, count: 3, kilograms: 42.5))
        let second = try capture()
        XCTAssertNil(store.previousVideoWeight(for: second, after: nil))
        XCTAssertNil(store.previousVideoWeight(for: second, after: UUID()))
        XCTAssertEqual(store.previousVideoWeight(for: second, after: first.clip.id), 42.5)
        XCTAssertFalse(store.confirmDraftVideoSet(second, after: first.clip.id, displayedWeight: nil))
        XCTAssertFalse(store.confirmDraftVideoSet(second, after: first.clip.id, displayedWeight: 41))
        XCTAssertEqual(store.data.workoutDraft?.sets.count, 1)
        XCTAssertNil(store.clips.first?.confirmedRepetitions)
        let old = try XCTUnwrap(store.data.workoutDraft?.sets.first)
        XCTAssertTrue(store.correctSet(old, in: draft.id, amount: 3, kilograms: 45, duringWorkout: true))
        XCTAssertFalse(store.confirmDraftVideoSet(second, after: first.clip.id, displayedWeight: 42.5))
        let changed = try XCTUnwrap(store.draftVideoSet(for: XCTUnwrap(store.videoReportItem(for: second.clip.id))))
        XCTAssertEqual(store.previousVideoWeight(for: changed, after: first.clip.id), 45)
        XCTAssertTrue(store.confirmDraftVideoSet(changed, after: first.clip.id, displayedWeight: 45))
        XCTAssertFalse(store.confirmDraftVideoSet(changed, after: first.clip.id, displayedWeight: 45))
        let resumed = FitnessStore(stateURL: state)
        XCTAssertEqual(resumed.data.workoutDraft?.sets.count, 2)
        let log = try XCTUnwrap(resumed.finishWorkout(draft.id))
        let history = FitnessStore(stateURL: state)
        let result = try XCTUnwrap(history.data.logs.first { $0.id == log.id })
        XCTAssertEqual(result.sets.map(\.reps), [3, 2])
        XCTAssertEqual(result.sets.compactMap(\.kilograms), [45, 45])
        XCTAssertEqual(result.sets.compactMap(\.videoClipID), [first.clip.id, second.clip.id])
        XCTAssertNil(history.previousVideoWeight(for: changed, after: first.clip.id))
        XCTAssertFalse(history.confirmDraftVideoSet(changed, after: first.clip.id, displayedWeight: 45))
    }

    @MainActor
    func testRepeatWeightCannotSkipAnInterveningSetOrCarryAcrossMovements() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = FitnessStore(stateURL: folder.appending(path: "state.json"))
        let draft = try XCTUnwrap(store.openWorkout(TrainingSession(name: "全身力量"), withinPlan: false))
        @MainActor func capture(_ station: GymStation) throws -> FitnessStore.DraftVideoSet {
            let file = folder.appending(path: UUID().uuidString + ".mov")
            try Data([1]).write(to: file)
            XCTAssertTrue(store.saveClip(file: file, station: station.rawValue, workoutID: draft.id))
            let id = try XCTUnwrap(store.clips.first?.id)
            XCTAssertTrue(store.saveReview(twoRepetitions(), for: id))
            return try XCTUnwrap(store.draftVideoSet(for: XCTUnwrap(store.videoReportItem(for: id))))
        }
        let first = try capture(.rack)
        XCTAssertTrue(store.saveDraftVideoSet(first, count: 2, kilograms: 55))
        let bench = try capture(.bench)
        XCTAssertNil(store.previousVideoWeight(for: bench, after: first.clip.id))
        let next = try capture(.rack)
        XCTAssertNil(store.previousVideoWeight(for: next, after: first.clip.id))
        XCTAssertTrue(store.confirmDraftVideoSet(next, after: bench.clip.id, displayedWeight: nil))
        let bare = try capture(.rack)
        XCTAssertNil(store.previousVideoWeight(for: bare, after: next.clip.id))
        XCTAssertTrue(store.saveDraftVideoSet(bare, count: 2, kilograms: 22.5))
        let last = try capture(.rack)
        XCTAssertEqual(store.previousVideoWeight(for: last, after: bare.clip.id), 22.5)
        XCTAssertTrue(store.addSet(SetRecord(exercise: "俯卧撑", reps: 5, kilograms: nil), to: draft.id, exerciseIndex: 0))
        XCTAssertNil(store.previousVideoWeight(for: last, after: bare.clip.id))
        XCTAssertFalse(store.confirmDraftVideoSet(last, after: bare.clip.id, displayedWeight: 22.5))
        XCTAssertTrue(store.saveDraftVideoSet(last, count: 4, kilograms: nil))
        XCTAssertNil(store.data.workoutDraft?.sets.last?.kilograms)
    }

    @MainActor
    func testOnlyVerifiedOpeningCanSkipLeadInAndManualSetInvalidatesOffer() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = FitnessStore(stateURL: folder.appending(path: "state.json"))
        let draft = try XCTUnwrap(store.openWorkout(TrainingSession(name: "腿日"), withinPlan: false))
        let file = folder.appending(path: "test.mov")
        try Data([1]).write(to: file)
        XCTAssertTrue(store.saveClip(file: file, station: GymStation.rack.rawValue, workoutID: draft.id))
        let id = try XCTUnwrap(store.clips.first?.id)
        func offer() throws -> FitnessStore.DraftVideoSet? {
            store.draftVideoSet(for: try XCTUnwrap(store.videoReportItem(for: id)))
        }
        var review = twoRepetitions(start: 0.33)
        review.requestedStart = 0.3
        XCTAssertTrue(store.saveReview(review, for: id))
        XCTAssertNil(try XCTUnwrap(offer()).suggestion)
        review.checkedSetup = true
        XCTAssertTrue(store.saveReview(review, for: id))
        let checked = try XCTUnwrap(offer())
        XCTAssertEqual(checked.suggestion, 2)
        XCTAssertTrue(review.startsMidClip)
        review.unconfirmedBendTime = 5.5
        XCTAssertTrue(store.saveReview(review, for: id))
        XCTAssertNil(try XCTUnwrap(offer()).suggestion)
        XCTAssertFalse(store.saveDraftVideoSet(checked, count: 2))
        XCTAssertTrue(store.saveReview(twoRepetitions(), for: id))
        let full = try XCTUnwrap(offer())
        let manual = SetRecord(exercise: full.context.exercise, reps: 8, kilograms: 50)
        XCTAssertTrue(store.addSet(manual, to: draft.id, exerciseIndex: 0))
        XCTAssertNil(try offer())
        XCTAssertFalse(store.saveDraftVideoSet(full, count: 2))
        XCTAssertNil(store.clips.first?.confirmedRepetitions)
        XCTAssertEqual(store.data.workoutDraft?.sets, [manual])
    }

    @MainActor
    func testQuickSetSavesOnlyOnTapAndPersistsOnceWithThePostAndOriginalReport() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let state = folder.appending(path: "state.json")
        let store = FitnessStore(stateURL: state)
        let draft = try XCTUnwrap(store.openWorkout(TrainingSession(name: "腿日"), withinPlan: false))
        let file = folder.appending(path: "test.mov")
        try Data([1]).write(to: file)
        XCTAssertTrue(store.saveClip(file: file, station: GymStation.rack.rawValue, workoutID: draft.id))
        let id = try XCTUnwrap(store.clips.first?.id)
        let review = twoRepetitions()
        XCTAssertTrue(store.saveReview(review, for: id))
        XCTAssertNil(store.quickSetContext(for: try XCTUnwrap(store.videoReportItem(for: id))))
        let log = try XCTUnwrap(store.finishWorkout(draft.id))
        XCTAssertTrue(store.addPost(text: "腿日", workout: log))
        let item = try XCTUnwrap(store.videoReportItem(for: id))
        let context = try XCTUnwrap(store.quickSetContext(for: item))
        XCTAssertTrue(store.data.logs[0].sets.isEmpty)
        XCTAssertNil(store.clips.first?.confirmedRepetitions)
        XCTAssertTrue(store.saveQuickSet(item.clip, expecting: context))
        XCTAssertFalse(store.saveQuickSet(item.clip, expecting: context))
        let reopened = FitnessStore(stateURL: state)
        let result = try XCTUnwrap(reopened.videoReportItem(for: id))
        XCTAssertEqual(result.clip.confirmedRepetitions, 2)
        XCTAssertEqual(result.currentReview, review)
        XCTAssertEqual(result.accounting, .recorded(reps: 2))
        XCTAssertNil(reopened.quickSetContext(for: result))
        let sets = reopened.data.logs[0].sets
        XCTAssertEqual(sets.count, 1)
        let set = try XCTUnwrap(sets.first)
        XCTAssertEqual(set.exercise, "杠铃背蹲")
        XCTAssertNil(set.kilograms)
        XCTAssertEqual(set.videoClipID, id)
        XCTAssertEqual(reopened.data.posts.first?.workout?.sets, sets)
        XCTAssertTrue(reopened.correctSet(set, in: log.id, amount: 2, kilograms: 40))
        XCTAssertEqual(reopened.data.logs[0].sets.first?.kilograms, 40)
        XCTAssertNotNil(reopened.videoReportItem(for: id)?.replay)
        XCTAssertFalse(reopened.saveQuickSet(item.clip, expecting: context))
    }

    @MainActor
    func testQuickSetDeclinesPartialMissingOrChangedRecordingAndStorageFailure() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let state = folder.appending(path: "state.json")
        let store = FitnessStore(stateURL: state)
        let draft = try XCTUnwrap(store.openWorkout(TrainingSession(name: "腿日"), withinPlan: false))
        let file = folder.appending(path: "test.mov")
        try Data([1]).write(to: file)
        XCTAssertTrue(store.saveClip(file: file, station: GymStation.rack.rawValue, workoutID: draft.id))
        let id = try XCTUnwrap(store.clips.first?.id)
        _ = try XCTUnwrap(store.finishWorkout(draft.id))
        XCTAssertTrue(store.saveReview(twoRepetitions(), for: id))
        let item = try XCTUnwrap(store.videoReportItem(for: id))
        let context = try XCTUnwrap(store.quickSetContext(for: item))
        var partial = twoRepetitions()
        partial.requestedStart = 0.1
        XCTAssertTrue(store.saveReview(partial, for: id))
        XCTAssertNil(store.quickSetContext(for: try XCTUnwrap(store.videoReportItem(for: id))))
        XCTAssertTrue(store.saveReview(twoRepetitions(secondAngle: 83), for: id))
        XCTAssertFalse(store.saveQuickSet(item.clip, expecting: context))
        let changed = try XCTUnwrap(store.videoReportItem(for: id))
        XCTAssertNotNil(store.quickSetContext(for: changed))
        let copy = folder.appending(path: "before.json")
        // Simulate a failed atomic write in a private test directory.
        try FileManager.default.moveItem(at: state, to: copy)
        try FileManager.default.createDirectory(at: state, withIntermediateDirectories: false)
        try Data([1]).write(to: state.appending(path: "occupied"))
        XCTAssertFalse(store.saveQuickSet(changed.clip, expecting: context))
        XCTAssertNotNil(store.storageError)
        XCTAssertNil(store.clips.first?.confirmedRepetitions)
        XCTAssertTrue(store.data.logs[0].sets.isEmpty)
        try FileManager.default.removeItem(at: state)
        try FileManager.default.moveItem(at: copy, to: state)
        try FileManager.default.removeItem(at: store.clipURL(item.clip))
        XCTAssertFalse(store.saveQuickSet(changed.clip, expecting: context))
        XCTAssertNil(store.clips.first?.confirmedRepetitions)
        XCTAssertTrue(store.data.logs[0].sets.isEmpty)
    }

    @MainActor
    func testQuickSetCannotDuplicateOrOverwriteAnExistingManualSet() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let state = folder.appending(path: "state.json")
        let store = FitnessStore(stateURL: state)
        let draft = try XCTUnwrap(store.openWorkout(TrainingSession(name: "腿日"), withinPlan: false))
        let file = folder.appending(path: "test.mov")
        try Data([1]).write(to: file)
        XCTAssertTrue(store.saveClip(file: file, station: GymStation.rack.rawValue, workoutID: draft.id))
        let id = try XCTUnwrap(store.clips.first?.id)
        XCTAssertTrue(store.saveReview(twoRepetitions(), for: id))
        let other = SetRecord(exercise: "杠铃背蹲", reps: 8, kilograms: 40)
        XCTAssertTrue(store.addSet(other, to: draft.id, exerciseIndex: 0))
        _ = try XCTUnwrap(store.finishWorkout(draft.id))
        let item = try XCTUnwrap(store.videoReportItem(for: id))
        XCTAssertEqual(item.suggestedCount, 2)
        XCTAssertNil(store.quickSetContext(for: item))
        let context = try XCTUnwrap(store.videoSetContext(for: id))
        XCTAssertFalse(store.saveQuickSet(item.clip, expecting: context))
        XCTAssertEqual(store.data.logs[0].sets, [other])
        XCTAssertNil(store.clips.first?.confirmedRepetitions)
    }

    @MainActor
    func testOlderAutomaticCountIsEasyToFindAndRequiresTwoExplicitDecisions() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let state = folder.appending(path: "state.json")
        let store = FitnessStore(stateURL: state)
        let draft = try XCTUnwrap(store.openWorkout(TrainingSession(name: "腿日"), withinPlan: false))
        func record(_ station: String) throws -> TrainingClip {
            let file = folder.appending(path: "clip.mov")
            try Data([1]).write(to: file)
            XCTAssertTrue(store.saveClip(file: file, station: station, workoutID: draft.id))
            return try XCTUnwrap(store.clips.first)
        }
        let earlier = try record(GymStation.rack.rawValue)
        let review = twoRepetitions()
        XCTAssertTrue(store.saveReview(review, for: earlier.id))
        let later = try record(GymStation.rack.rawValue)
        _ = try record("仅保存录像")
        let log = try XCTUnwrap(store.finishWorkout(draft.id))
        let reopened = FitnessStore(stateURL: state)
        let report = reopened.videoReport(for: log.id)
        XCTAssertFalse(report.items.prefix(2).contains { $0.id == earlier.id })
        XCTAssertEqual(report.reviewQueue.map(\.id), [later.id, earlier.id])
        XCTAssertEqual(report.reviewQueue.last?.suggestedCount, 2)
        XCTAssertNotNil(report.reviewQueue.last?.replay?.comparison)
        XCTAssertNotNil(reopened.videoReportItem(for: earlier.id)?.replay?.comparison)
        XCTAssertEqual(reopened.videoReportItem(for: later.id)?.number, report.items[1].number)
        XCTAssertTrue(reopened.data.logs[0].sets.isEmpty)
        XCTAssertTrue(reopened.confirmRepetitions(3, for: earlier.id))
        let checked = reopened.videoReport(for: log.id).reviewQueue.last
        XCTAssertNil(checked?.suggestedCount)
        XCTAssertEqual(checked?.accounting, .notRecorded(confirmed: 3))
        XCTAssertNil(checked?.replay)
        XCTAssertTrue(reopened.data.logs[0].sets.isEmpty)
        XCTAssertTrue(reopened.saveVideoSet(for: earlier.id, count: 3, replacing: nil, kilograms: nil))
        XCTAssertTrue(reopened.confirmRepetitions(nil, for: earlier.id))
        let final = FitnessStore(stateURL: state)
        let saved = final.videoReport(for: log.id)
        XCTAssertEqual(saved.reviewQueue.map(\.id), [later.id])
        XCTAssertEqual(saved.items.last?.accounting, .recorded(reps: 3))
        XCTAssertNil(saved.items.last?.suggestedCount)
        XCTAssertNil(saved.items.last?.replay)
        XCTAssertNotNil(final.videoReportItem(for: earlier.id)?.replayNotice)
        XCTAssertNil(final.videoReportItem(for: earlier.id)?.replay)
        XCTAssertTrue(final.confirmRepetitions(2, for: earlier.id))
        XCTAssertEqual(final.videoReportItem(for: earlier.id)?.accounting, .mismatch(confirmed: 2, recorded: 3))
        XCTAssertNil(final.videoReportItem(for: earlier.id)?.replay)
        XCTAssertEqual(final.data.logs[0].sets.map(\.reps), [3])
        let oldSet = try XCTUnwrap(final.data.logs[0].sets.first)
        XCTAssertTrue(final.correctSet(oldSet, in: log.id, amount: 2, kilograms: nil))
        XCTAssertNotNil(final.videoReportItem(for: earlier.id)?.replay?.comparison)
        final.removeClip(earlier)
        XCTAssertNil(final.videoReportItem(for: earlier.id))
    }

    func testOnlyACompleteCurrentAnalysisCanPrefillTheCount() {
        var clip = TrainingClip(station: GymStation.rack.rawValue, workoutID: UUID())
        let review = MotionReview(start: 0, end: 6, completions: [2, 5], visibleSamples: 48,
                                  samples: 48, interrupted: false)
        clip.review = review
        XCTAssertEqual(clip.suggestedCount, 2)
        clip.review?.requestedEnd = 6.1
        XCTAssertNil(clip.suggestedCount)
        clip.review = review
        clip.review?.longestJointGap = 1
        XCTAssertNil(clip.suggestedCount)
        clip.review = review
        clip.analysisFailure = .choosePerson
        XCTAssertNil(clip.suggestedCount)
        clip.analysisFailure = nil
        clip.pendingAnalysis = ClipAnalysisSelection(requestedTime: 0, frameTime: 0,
            torso: TorsoLocation(center: .zero, span: 0.1))
        XCTAssertNil(clip.suggestedCount)
        clip.pendingAnalysis = nil
        clip.confirmedRepetitions = 0
        XCTAssertNil(clip.suggestedCount)
    }

    func testReanalysisStatusStaysVisibleAlongsideCheckedCounts() {
        var clip = TrainingClip(station: GymStation.rack.rawValue, workoutID: UUID())
        let linked = SetRecord(exercise: ImportedExercise.squat.rawValue, reps: 7, kilograms: 30, videoClipID: clip.id)
        for phase in [WorkoutVideoReport.Phase.running, .queued, .paused, .failed] {
            func item(_ sets: [SetRecord]) -> WorkoutVideoReport.Item {
                .init(clip: clip, number: 1, phase: phase, sets: sets)
            }
            clip.confirmedRepetitions = nil
            XCTAssertFalse(item([]).showsAnalysisSeparately)
            XCTAssertTrue(item([linked]).showsAnalysisSeparately)
            clip.confirmedRepetitions = 0
            XCTAssertTrue(item([]).showsAnalysisSeparately)
            clip.confirmedRepetitions = 8
            XCTAssertTrue(item([]).showsAnalysisSeparately)
            XCTAssertTrue(item([linked]).showsAnalysisSeparately)
            XCTAssertEqual(item([linked]).accounting, .mismatch(confirmed: 8, recorded: 7))
            XCTAssertNil(item([linked]).suggestedCount)
        }
    }

    @MainActor
    func testCompletedAnalysisAndVerificationDoNotRecordOrOverwriteASet() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let state = folder.appending(path: "state.json")
        let store = FitnessStore(stateURL: state)
        let draft = try XCTUnwrap(store.openWorkout(TrainingSession(name: "腿日"), withinPlan: false))
        let source = folder.appending(path: "input.mov")
        try Data([1]).write(to: source)
        XCTAssertTrue(store.saveClip(file: source, station: GymStation.rack.rawValue, workoutID: draft.id))
        let clip = try XCTUnwrap(store.clips.first)
        let review = MotionReview(start: 0, end: 6, completions: [2, 5], visibleSamples: 48,
                                  samples: 48, interrupted: false)
        XCTAssertTrue(store.saveReview(review, for: clip.id))
        let automatic = store.videoReport(for: draft.id)
        XCTAssertEqual(automatic.items.first?.phase, .complete)
        XCTAssertEqual(automatic.items.first?.accounting, .unconfirmed)
        XCTAssertTrue(automatic.actionable.isEmpty)
        XCTAssertTrue(store.confirmRepetitions(0, for: clip.id))
        XCTAssertEqual(store.videoReport(for: draft.id).items.first?.accounting, .zero)
        XCTAssertTrue(store.videoReport(for: draft.id).actionable.isEmpty)
        XCTAssertFalse(store.saveVideoSet(for: clip.id, count: 0, replacing: nil, kilograms: nil))

        XCTAssertTrue(store.confirmRepetitions(7, for: clip.id))
        let verified = store.videoReport(for: draft.id)
        XCTAssertEqual(verified.items.first?.phase, .complete)
        XCTAssertEqual(verified.actionable.first?.accounting, .notRecorded(confirmed: 7))
        XCTAssertEqual(store.data.workoutDraft?.sets.count, 0)
        XCTAssertTrue(store.saveVideoSet(for: clip.id, count: 7, replacing: nil, kilograms: 35))
        XCTAssertEqual(store.videoReport(for: draft.id).items.first?.accounting, .recorded(reps: 7))
        XCTAssertTrue(store.videoReport(for: draft.id).actionable.isEmpty)
        let log = try XCTUnwrap(store.finishWorkout(draft.id))
        XCTAssertTrue(store.confirmRepetitions(8, for: clip.id))
        XCTAssertEqual(store.videoReport(for: log.id).actionable.first?.accounting, .mismatch(confirmed: 8, recorded: 7))
        XCTAssertTrue(store.confirmRepetitions(0, for: clip.id))

        let reopened = FitnessStore(stateURL: state)
        let changed = reopened.videoReport(for: log.id)
        XCTAssertEqual(changed.actionable.first?.accounting, .mismatch(confirmed: 0, recorded: 7))
        XCTAssertEqual(reopened.data.logs.first?.sets, log.sets)
        XCTAssertTrue(reopened.confirmRepetitions(nil, for: clip.id))
        XCTAssertEqual(reopened.videoReport(for: log.id).items.first?.accounting, .recorded(reps: 7))
        XCTAssertTrue(reopened.confirmRepetitions(7, for: clip.id))
        let group = try XCTUnwrap(log.sets.first)
        XCTAssertTrue(reopened.correctSet(group, in: log.id, amount: 9, kilograms: 35))
        XCTAssertEqual(reopened.videoReport(for: log.id).actionable.first?.accounting, .mismatch(confirmed: 7, recorded: 9))
        reopened.removeClip(clip)
        XCTAssertTrue(reopened.videoReport(for: log.id).items.isEmpty)
        XCTAssertEqual(reopened.data.logs.first?.repetitions, 9)
    }

    @MainActor
    func testAccountingRequiresAnExistingWorkoutAndItsOwnClipLink() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = FitnessStore(stateURL: folder.appending(path: "state.json"))
        let draft = try XCTUnwrap(store.openWorkout(TrainingSession(name: "腿日"), withinPlan: false))
        let source = folder.appending(path: "input.mov")
        try Data([1]).write(to: source)
        XCTAssertTrue(store.saveClip(file: source, station: GymStation.legPress.rawValue, workoutID: draft.id))
        let clip = try XCTUnwrap(store.clips.first)
        let name = try XCTUnwrap(clip.recordedExerciseName)
        XCTAssertTrue(store.confirmRepetitions(7, for: clip.id))
        let manual = SetRecord(exercise: name, reps: 7, kilograms: 40)
        let otherClip = SetRecord(exercise: name, reps: 7, kilograms: 40, videoClipID: UUID())
        XCTAssertTrue(store.addSet(manual, to: draft.id, exerciseIndex: 0))
        XCTAssertTrue(store.addSet(otherClip, to: draft.id, exerciseIndex: 0))
        let log = try XCTUnwrap(store.finishWorkout(draft.id))
        let next = try XCTUnwrap(store.openWorkout(TrainingSession(name: "腿日"), withinPlan: false))
        let wrongWorkout = SetRecord(exercise: name, reps: 7, kilograms: 40, videoClipID: clip.id)
        XCTAssertTrue(store.addSet(wrongWorkout, to: next.id, exerciseIndex: 0))
        XCTAssertTrue(store.videoReport(for: next.id).items.isEmpty)
        XCTAssertEqual(store.videoReport(for: log.id).items.first?.accounting, .notRecorded(confirmed: 7))
        XCTAssertTrue(store.saveVideoSet(for: clip.id, count: 7, replacing: manual, kilograms: nil))
        XCTAssertEqual(store.videoReport(for: log.id).items.first?.accounting, .recorded(reps: 7))
        XCTAssertEqual(store.data.logs.first?.sets.count, 2)
        store.removeWorkout(log.id)
        let orphan = store.videoReport(for: log.id)
        XCTAssertEqual(orphan.items.first?.accounting, .unavailable)
        XCTAssertTrue(orphan.actionable.isEmpty)
    }

    @MainActor
    func testReportSeparatesWorkoutsAndKeepsUnsavedClipsVisibleDuringQueueChanges() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = FitnessStore(stateURL: folder.appending(path: "state.json"))
        let draft = try XCTUnwrap(store.openWorkout(TrainingSession(name: "腿日"), withinPlan: false))
        let source = folder.appending(path: "input.mov")
        func save(_ station: String, _ workout: UUID?) throws -> TrainingClip {
            try Data([1]).write(to: source)
            XCTAssertTrue(store.saveClip(file: source, station: station, workoutID: workout))
            return try XCTUnwrap(store.clips.first)
        }
        _ = try save("深蹲架", nil)
        let a = try save("深蹲架", draft.id)
        let b = try save("卧推凳", draft.id)
        let c = try save("斜轨腿举机", draft.id)
        let d = try save("仅保存录像", draft.id)
        XCTAssertNotNil(store.reservePhoneClip(station: "俯卧撑", workoutID: draft.id))
        let target = ClipAnalysisSelection(requestedTime: 0, frameTime: 0,
            torso: TorsoLocation(center: CGPoint(x: 0.3, y: 0.5), span: 0.2))
        XCTAssertTrue(store.enqueueAnalysis(for: a.id, selection: target))
        XCTAssertTrue(store.enqueueAnalysis(for: b.id, selection: target))
        let log = try XCTUnwrap(store.finishWorkout(draft.id))
        let current = store.videoReport(for: log.id)
        XCTAssertEqual(current.items.map(\.id), [d.id, c.id, b.id, a.id])
        XCTAssertEqual(current.items.map(\.phase), [.playback, .check, .queued, .running])
        XCTAssertEqual(current.items.map(\.accounting), [.unavailable, .unconfirmed, .unconfirmed, .unconfirmed])
        XCTAssertEqual(current.running?.number, 1)
        XCTAssertEqual(current.unsaved, 1)
        XCTAssertEqual(current.actionable.map(\.id), [c.id])
        XCTAssertEqual(store.reportSummary(log), "1 段分析中 · 1 段排队 · 1 段待核对 · 1 段仅回看 · 1 段待保存")
        store.suspendPendingAnalyses()
        XCTAssertEqual(store.videoReport(for: log.id).count(.paused), 2)
        store.resumePendingAnalyses()
        store.cancelAnalysis(for: a.id)
        XCTAssertEqual(store.videoReport(for: log.id).running?.id, b.id)
        XCTAssertEqual(store.videoReport(for: log.id).count(.choose), 1)
        store.cancelAnalysis(for: b.id)
        XCTAssertNil(store.videoReport(for: log.id).running)
        XCTAssertTrue(store.confirmRepetitions(7, for: c.id))
        XCTAssertEqual(store.videoReport(for: log.id).count(.complete), 1)
        XCTAssertTrue(store.data.logs[0].sets.isEmpty)
        XCTAssertTrue(store.videoReport(for: UUID()).summary.isEmpty)
    }
}
