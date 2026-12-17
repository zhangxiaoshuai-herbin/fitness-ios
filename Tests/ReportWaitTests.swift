import XCTest
@testable import Fitness

final class ReportWaitTests: XCTestCase {
    private let workout = UUID()
    private let result = MotionReview(start: 0, end: 1, completions: [1], visibleSamples: 8,
                                      samples: 8, interrupted: false, processingSeconds: 0.25)

    private func item(_ phase: WorkoutVideoReport.Phase, hasReview: Bool = false,
                      station: String = GymStation.bench.rawValue, unrelated: Bool = false) -> WorkoutVideoReport.Item {
        let clip = TrainingClip(station: station, workoutID: unrelated ? UUID() : workout, review: hasReview ? result : nil)
        return .init(clip: clip, number: 1, phase: phase)
    }

    func testOnlyWorkInFlightAtFinishIsTimedAndTheSummaryNeverWaitsForIt() throws {
        let ready = item(.complete, hasReview: true), running = item(.running, hasReview: true)
        let queued = item(.queued), partial = item(.check, hasReview: true)
        let ignored = [item(.complete), item(.check), item(.failed, hasReview: true), item(.choose),
                       item(.playback, station: ImportedExercise.other.station), item(.running, unrelated: true)]
        let videos = WorkoutVideoReport(items: [ready, running, queued, partial] + ignored, unsaved: 1)
        var wait = try XCTUnwrap(ReportWait(workout: workout, start: 20, saved: 20.125, report: videos))
        XCTAssertEqual(wait.write, 0.125)
        XCTAssertNil(wait.summary)
        XCTAssertEqual(wait.videos, [ready.id: .alreadySaved, running.id: .waiting, queued.id: .waiting, partial.id: .alreadySaved])
        wait.showSummary(at: 20.25)
        wait.showSummary(at: 25)
        wait.finishVideo(running.id, at: 22)
        wait.finishVideo(queued.id, at: 28)
        wait.finishVideo(ready.id, at: 30)
        wait.finishVideo(ignored[0].id, at: 34)
        XCTAssertEqual(wait.summary, 0.25)
        XCTAssertEqual(wait.videos[running.id], .saved(2))
        XCTAssertEqual(wait.videos[queued.id], .saved(8))
        XCTAssertEqual(wait.videos[ready.id], .alreadySaved)
        XCTAssertNil(wait.videos[ignored[0].id])
    }

    func testCancelOrBackgroundNeverCreditsAReplacementOrAnInterruptedWait() throws {
        let first = item(.running), next = item(.queued), last = item(.queued)
        let videos = WorkoutVideoReport(items: [first, next, last], unsaved: 0)
        var wait = try XCTUnwrap(ReportWait(workout: workout, start: 2, saved: 2.1, report: videos))
        wait.finishVideo(first.id, at: 2.2)
        wait.finishVideo(next.id, at: nil)
        wait.finishVideo(next.id, at: 3)
        wait.interrupt()
        wait.finishVideo(last.id, at: 3.5)
        wait.showSummary(at: 4)
        XCTAssertNil(wait.summary)
        XCTAssertEqual(wait.videos[first.id], .saved(2.2 - 2))
        XCTAssertEqual(wait.videos[next.id], .stopped)
        XCTAssertEqual(wait.videos[last.id], .stopped)
        wait.remove([last.id])
        XCTAssertNil(wait.videos[last.id])
    }

    func testInvalidClockDoesNotManufactureAZeroWait() throws {
        let clip = item(.running)
        let report = WorkoutVideoReport(items: [clip], unsaved: 0)
        for start in [Double.nan, -Double.infinity, -1, 21] {
            XCTAssertNil(ReportWait(workout: workout, start: start, saved: 20, report: report))
        }
        var wait = try XCTUnwrap(ReportWait(workout: workout, start: 10, saved: 10.5, report: report))
        wait.showSummary(at: .infinity)
        wait.showSummary(at: 10.4)
        XCTAssertNil(wait.summary)
        wait.finishVideo(clip.id, at: 10.2)
        XCTAssertEqual(wait.videos[clip.id], .stopped)
        XCTAssertEqual(ReportWait.seconds(0.001), "不到 0.01 秒")
    }

    @MainActor
    func testSaveAndFirstRecapAreObservableWhileTheActualQueueIsBlocked() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let state = root.appending(path: "state.json")
        let store = FitnessStore(stateURL: state)
        let draft = try XCTUnwrap(store.openWorkout(TrainingSession(name: "两段录像"), withinPlan: false))
        var ids: [UUID] = []
        for _ in 0..<2 {
            let url = root.appending(path: "clip.mov")
            try Data([1]).write(to: url)
            XCTAssertTrue(store.saveClip(file: url, station: GymStation.bench.rawValue, workoutID: draft.id))
            ids.append(try XCTUnwrap(store.clips.first?.id))
        }
        let result = self.result
        let (barrier, release) = AsyncStream<Void>.makeStream()
        defer { release.finish() }
        let run = try XCTUnwrap(store.startAnalysis(for: ids[0]) { _ in
            for await _ in barrier {}
            return result
        })
        XCTAssertTrue(store.enqueueAnalysis(for: ids[1]) { _ in result })
        XCTAssertEqual(store.finishWorkout(draft.id)?.capturedClips, 2)
        store.markRecapReady(for: UUID())
        XCTAssertNil(store.latestReportWait?.summary)
        store.markRecapReady(for: draft.id)
        let first = try XCTUnwrap(store.latestReportWait)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(first.summary), first.write)
        XCTAssertEqual(first.videos, [ids[0]: .waiting, ids[1]: .waiting])
        XCTAssertNotNil(store.finishWorkout(draft.id))
        XCTAssertEqual(store.latestReportWait, first)
        let reopened = FitnessStore(stateURL: state)
        XCTAssertNil(reopened.latestReportWait)
        XCTAssertEqual(reopened.data.logs.first?.id, draft.id)
        store.cancelAnalysis(for: ids[1])
        XCTAssertEqual(store.latestReportWait?.videos[ids[1]], .stopped)
        release.finish()
        await run.value
        guard case .saved(let elapsed) = store.latestReportWait?.videos[ids[0]] else { return XCTFail("Missing durable result") }
        XCTAssertGreaterThanOrEqual(elapsed, try XCTUnwrap(first.summary))
        XCTAssertEqual(store.clips.first { $0.id == ids[0] }?.review, result)
        store.removeWorkout(draft.id)
        XCTAssertNil(store.latestReportWait)
    }
}
