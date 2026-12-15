import XCTest
@testable import Fitness

final class WorkoutVideoReportTests: XCTestCase {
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
