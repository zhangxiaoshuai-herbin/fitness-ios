import XCTest
@testable import Fitness

final class TrackingRecoveryJobTests: XCTestCase {
    private let prefix = MotionReview(start: 0.04, end: 3.95, completions: [2.5],
        visibleSamples: 30, samples: 31, interrupted: true,
        cycles: [ObservedCycle(start: 0.5, bent: 1.5, end: 2.5)],
        stopReason: .uncertainMatch, requestedEnd: 9.75)
    private let next = MotionReview(start: 5.04, end: 9.68, completions: [8.6],
        visibleSamples: 35, samples: 37, interrupted: false,
        cycles: [ObservedCycle(start: 6.5, bent: 7.3, end: 8.6)],
        requestedStart: 5, requestedEnd: 9.75)
    private let chosen = ClipAnalysisSelection(requestedTime: 5, frameTime: 5.04,
        torso: TorsoLocation(center: CGPoint(x: 0.5, y: 0.48), span: 0.18),
        requestedEnd: 9.75, resumeAfter: 3.95)

    @MainActor
    private func prepare(in folder: URL) throws -> (URL, FitnessStore, TrainingClip, WorkoutLog) {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let state = folder.appending(path: "state.json")
        let store = FitnessStore(stateURL: state)
        let workout = try XCTUnwrap(store.openWorkout(TrainingSession(name: "练腿"), withinPlan: false))
        let movie = folder.appending(path: "fixture.mov")
        try Data([1]).write(to: movie)
        XCTAssertTrue(store.saveClip(file: movie, station: GymStation.rack.rawValue, workoutID: workout.id))
        let clip = try XCTUnwrap(store.clips.first)
        XCTAssertTrue(store.saveReview(prefix, for: clip.id))
        XCTAssertTrue(store.confirmRepetitions(7, for: clip.id))
        XCTAssertTrue(store.saveVideoSet(for: clip.id, count: 7, replacing: nil, kilograms: 40))
        let log = try XCTUnwrap(store.finishWorkout(workout.id))
        return (state, store, clip, log)
    }

    @MainActor
    func testRestoredContinuationCommitsOnceAndPreservesManualGroup() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let (state, store, clip, log) = try prepare(in: folder)
        store.pauseAnalysesForBackground()
        var stale = chosen
        stale.resumeAfter = 2.5
        XCTAssertFalse(store.enqueueAnalysis(for: clip.id, selection: stale))
        XCTAssertTrue(store.enqueueAnalysis(for: clip.id, selection: chosen))
        XCTAssertFalse(store.enqueueAnalysis(for: clip.id, selection: chosen))
        store.suspendPendingAnalyses()
        let reopened = FitnessStore(stateURL: state)
        XCTAssertEqual(reopened.clips.first?.pendingAnalysis, chosen)
        let tail = next
        let job = try XCTUnwrap(reopened.startAnalysis(for: clip.id) { _ in tail })
        await job.value

        let final = FitnessStore(stateURL: state)
        let saved = try XCTUnwrap(final.clips.first)
        XCTAssertNil(saved.pendingAnalysis)
        XCTAssertNil(saved.analysisFailure)
        XCTAssertEqual(saved.confirmedRepetitions, 7)
        XCTAssertEqual(saved.review?.completions, [2.5, 8.6])
        XCTAssertEqual(saved.review?.skippedRanges, [TrackingGap(start: 3.95, end: 5.04, reason: .uncertainMatch)])
        XCTAssertEqual(final.data.logs.first, log)
        XCTAssertEqual(final.videoReport(for: log.id).items.first?.accounting, .recorded(reps: 7))
        XCTAssertFalse(final.enqueueAnalysis(for: clip.id, selection: chosen))
        XCTAssertTrue(final.confirmRepetitions(nil, for: clip.id))
        let item = try XCTUnwrap(final.videoReport(for: log.id).actionable.first)
        XCTAssertEqual(item.phase, .check)
        XCTAssertEqual(item.reviewTarget?.time, 2.95)
        XCTAssertEqual(item.reviewTarget?.label, "回看未跟踪的片段")
        XCTAssertEqual(final.data.logs.first?.sets.first?.kilograms, 40)
    }

    @MainActor
    func testAbandonedFailedAndRejectedContinuationsRetainLastAcceptedFrames() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let (state, store, clip, log) = try prepare(in: folder)
        XCTAssertTrue(store.enqueueAnalysis(for: clip.id, selection: chosen))
        store.cancelAnalysis(for: clip.id)
        XCTAssertNil(store.clips.first?.pendingAnalysis)
        XCTAssertEqual(store.clips.first?.review, prefix)
        XCTAssertTrue(store.enqueueAnalysis(for: clip.id, selection: chosen))
        store.suspendPendingAnalyses()
        let job = try XCTUnwrap(store.startAnalysis(for: clip.id) { _ in throw CocoaError(.fileReadCorruptFile) })
        await job.value
        let reopened = FitnessStore(stateURL: state)
        XCTAssertEqual(reopened.clips.first?.analysisFailure?.retrySelection, chosen)
        XCTAssertEqual(reopened.clips.first?.review, prefix)
        XCTAssertTrue(reopened.retryAnalysis(for: clip.id))
        reopened.suspendPendingAnalyses()
        // A cropped or stale decoder result must not replace the previous analysis.
        let old = prefix
        let bad = try XCTUnwrap(reopened.startAnalysis(for: clip.id) { _ in old })
        await bad.value
        let final = FitnessStore(stateURL: state)
        XCTAssertEqual(final.clips.first?.analysisFailure, .choosePerson)
        XCTAssertEqual(final.clips.first?.review, prefix)
        XCTAssertEqual(final.clips.first?.confirmedRepetitions, 7)
        XCTAssertEqual(final.data.logs.first, log)
        XCTAssertTrue(final.enqueueAnalysis(for: clip.id, selection: chosen))
        final.cancelAnalysis(for: clip.id)
    }

    func testContinuationSliderNeverPointsIntoPreviousSegmentOrTruncatedTail() {
        let draft = ClipSelectionDraft(continuing: prefix)
        XCTAssertEqual(draft.first, 4)
        XCTAssertEqual(draft.window, ClipWindow(start: 4, end: 9.75))
        XCTAssertEqual(draft.window.lastStart(duration: 10), 8.5)
        XCTAssertFalse(draft.canOpen(duration: 8))
        XCTAssertTrue(draft.canOpen(duration: 10))
        var untrimmed = prefix
        untrimmed.requestedEnd = nil
        XCTAssertFalse(ClipSelectionDraft(continuing: untrimmed).canOpen(duration: 5.24))
        XCTAssertTrue(ClipSelectionDraft(continuing: untrimmed).canOpen(duration: 5.25))
    }
}
