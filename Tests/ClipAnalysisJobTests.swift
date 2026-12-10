import XCTest
@testable import Fitness

final class ClipAnalysisJobTests: XCTestCase {
    @MainActor
    func testTrainingCanFinishDuringAnalysisAndSavedResultSurvivesRelaunch() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let state = folder.appending(path: "state.json")
        let store = FitnessStore(stateURL: state)
        let draft = try XCTUnwrap(store.openWorkout(TrainingSession(name: "深蹲"), withinPlan: false))
        let movie = folder.appending(path: "movie.mov")
        try Data([1]).write(to: movie)
        XCTAssertTrue(store.saveClip(file: movie, station: "深蹲架", workoutID: draft.id))
        let clip = try XCTUnwrap(store.clips.first)
        let review = MotionReview(start: 0, end: 2, completions: [2], visibleSamples: 9, samples: 9, interrupted: false)
        let job = try XCTUnwrap(store.startAnalysis(for: clip.id) { progress in
            await progress(0.5)
            return review
        })
        XCTAssertNil(store.startAnalysis(for: clip.id) { _ in review })
        XCTAssertEqual(store.analyzingClip, clip.id)
        XCTAssertFalse(store.confirmRepetitions(-1, for: clip.id))
        XCTAssertTrue(store.confirmRepetitions(3, for: clip.id))
        XCTAssertEqual(store.finishWorkout(draft.id)?.id, draft.id)
        await job.value
        XCTAssertNil(store.analyzingClip)
        let reopened = FitnessStore(stateURL: state)
        XCTAssertEqual(reopened.clips.first?.review, review)
        XCTAssertEqual(reopened.clips.first?.confirmedRepetitions, 3)
        XCTAssertTrue(reopened.confirmRepetitions(nil, for: clip.id))
        XCTAssertNil(reopened.clips.first?.confirmedRepetitions)
        XCTAssertEqual(reopened.clips.first?.workoutID, reopened.data.logs.first?.id)
    }

    @MainActor
    func testDeletingClipPreventsPendingAnalysisFromWritingItBack() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = FitnessStore(stateURL: folder.appending(path: "state.json"))
        let movie = folder.appending(path: "movie.mov")
        try Data([1]).write(to: movie)
        XCTAssertTrue(store.saveClip(file: movie, station: "卧推凳", workoutID: nil))
        let clip = try XCTUnwrap(store.clips.first)
        let job = try XCTUnwrap(store.startAnalysis(for: clip.id) { _ in
            MotionReview(start: 0, end: 2, completions: [], visibleSamples: 9, samples: 9, interrupted: false)
        })
        store.removeClip(clip)
        await job.value
        XCTAssertNil(store.analyzingClip)
        XCTAssertTrue(store.clips.isEmpty)
        XCTAssertNil(store.analysisFailures[clip.id])
    }

    @MainActor
    func testCancelledAnalysisCannotReplaceANewerReport() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = FitnessStore(stateURL: folder.appending(path: "state.json"))
        let movie = folder.appending(path: "movie.mov")
        try Data([1]).write(to: movie)
        XCTAssertTrue(store.saveClip(file: movie, station: "深蹲架", workoutID: nil))
        let clip = try XCTUnwrap(store.clips.first)
        let began = expectation(description: "分析已经开始")
        let (barrier, release) = AsyncStream<Void>.makeStream()
        let old = MotionReview(start: 0, end: 1, completions: [], visibleSamples: 1, samples: 5, interrupted: true)
        let first = try XCTUnwrap(store.startAnalysis(for: clip.id) { _ in
            began.fulfill()
            for await _ in barrier { break }
            return old
        })
        await fulfillment(of: [began], timeout: 4)
        store.cancelAnalysis(for: clip.id)
        let new = MotionReview(start: 2, end: 6, completions: [4,6], visibleSamples: 16, samples: 17, interrupted: false)
        let replacement = try XCTUnwrap(store.startAnalysis(for: clip.id) { _ in new })
        release.finish()
        await replacement.value
        await first.value
        XCTAssertEqual(store.clips.first?.review, new)
        XCTAssertNil(store.analyzingClip)
    }
}
