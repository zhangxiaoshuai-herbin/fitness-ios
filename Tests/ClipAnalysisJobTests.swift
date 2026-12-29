import XCTest
@testable import Fitness

final class ClipAnalysisJobTests: XCTestCase {
    @MainActor
    func testUnavailablePoseModelKeepsMovieAndSelectionWithoutCounting() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let state = folder.appending(path: "state.json")
        let store = FitnessStore(stateURL: state)
        let movie = folder.appending(path: "movie.mov")
        let original = Data([3, 1, 4, 1, 5])
        try original.write(to: movie)
        XCTAssertTrue(store.saveClip(file: movie, station: GymStation.rack.rawValue, workoutID: nil))
        let clip = try XCTUnwrap(store.clips.first)
        let target = ClipAnalysisSelection(requestedTime: 0, frameTime: 0,
                                          torso: TorsoLocation(center: CGPoint(x: 0.6, y: 0.4), span: 0.2),
                                          queuedAt: Date(timeIntervalSince1970: 45))
        XCTAssertTrue(store.enqueueAnalysis(for: clip.id, selection: target))
        store.suspendPendingAnalyses()
        let failed = try XCTUnwrap(store.startAnalysis(for: clip.id) { _ in
            throw NSError(domain: "com.apple.Vision", code: 9,
                          userInfo: [NSLocalizedDescriptionKey: "sensitive-model-path"])
        })
        await failed.value
        let reopened = FitnessStore(stateURL: state)
        let saved = try XCTUnwrap(reopened.clips.first)
        XCTAssertEqual(try Data(contentsOf: reopened.clipURL(saved)), original)
        XCTAssertEqual(saved.analysisFailure, .poseUnavailable(target))
        XCTAssertNil(saved.review)
        XCTAssertNil(saved.confirmedRepetitions)
        XCTAssertTrue(reopened.analysisLabel(for: saved).contains("人体识别"))
        XCTAssertFalse(try String(contentsOf: state, encoding: .utf8).contains("sensitive-model-path"))
        XCTAssertFalse(ClipAnalysisFailure.isPoseUnavailable(NSError(domain: "other", code: 9)))
        XCTAssertFalse(ClipAnalysisFailure.isPoseUnavailable(NSError(domain: "com.apple.Vision", code: 1)))
        XCTAssertTrue(reopened.retryAnalysis(for: saved.id))
        XCTAssertEqual(reopened.clips.first?.pendingAnalysis?.torso, target.torso)
        reopened.suspendPendingAnalyses()
    }

    @MainActor
    func testFailedAnalysisSurvivesRelaunchAndOnlyRetriesTheSelectedPerson() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let state = folder.appending(path: "state.json")
        let store = FitnessStore(stateURL: state)
        let movie = folder.appending(path: "movie.mov")
        try Data([1]).write(to: movie)
        XCTAssertTrue(store.saveClip(file: movie, station: GymStation.pushup.rawValue, workoutID: nil))
        let clip = try XCTUnwrap(store.clips.first)
        let oldReview = MotionReview(start: 0, end: 2, completions: [2], visibleSamples: 9, samples: 9, interrupted: false)
        XCTAssertTrue(store.saveReview(oldReview, for: clip.id))
        XCTAssertTrue(store.confirmRepetitions(3, for: clip.id))
        let target = ClipAnalysisSelection(requestedTime: 1.25, frameTime: 1.27,
                                           torso: TorsoLocation(center: CGPoint(x: 0.6, y: 0.4), span: 0.2),
                                           queuedAt: Date(timeIntervalSince1970: 42), requestedEnd: 5.75)
        XCTAssertTrue(store.enqueueAnalysis(for: clip.id, selection: target))
        store.suspendPendingAnalyses()
        let failed = try XCTUnwrap(store.startAnalysis(for: clip.id) { _ in throw CocoaError(.fileReadUnknown) })
        await failed.value

        let reopened = FitnessStore(stateURL: state)
        reopened.resumePendingAnalyses()
        XCTAssertNil(reopened.analyzingClip)
        let saved = try XCTUnwrap(reopened.clips.first)
        XCTAssertEqual(saved.analysisFailure?.retrySelection, target)
        XCTAssertNil(saved.pendingAnalysis)
        XCTAssertEqual(saved.review, oldReview)
        XCTAssertEqual(saved.confirmedRepetitions, 3)
        XCTAssertEqual(reopened.analysisLabel(for: saved), saved.analysisFailure?.message)
        XCTAssertTrue(reopened.retryAnalysis(for: clip.id))
        XCTAssertFalse(reopened.retryAnalysis(for: clip.id))
        let retry = try XCTUnwrap(reopened.clips.first?.pendingAnalysis)
        XCTAssertEqual(retry.torso, target.torso)
        XCTAssertEqual(retry.frameTime, target.frameTime)
        XCTAssertEqual(retry.requestedTime, target.requestedTime)
        XCTAssertEqual(retry.requestedEnd, 5.75)
        XCTAssertGreaterThan(retry.queuedAt, target.queuedAt)

        reopened.suspendPendingAnalyses()
        let lost = try XCTUnwrap(reopened.startAnalysis(for: clip.id) { _ in throw ClipSelectionLost() })
        await lost.value
        let afterLoss = FitnessStore(stateURL: state)
        XCTAssertEqual(afterLoss.clips.first?.analysisFailure, .choosePerson)
        XCTAssertFalse(afterLoss.retryAnalysis(for: clip.id))
        XCTAssertTrue(afterLoss.enqueueAnalysis(for: clip.id, selection: target))
        XCTAssertNil(afterLoss.clips.first?.analysisFailure)
        afterLoss.cancelAnalysis(for: clip.id)
        XCTAssertEqual(afterLoss.clips.first?.review, oldReview)
        XCTAssertEqual(afterLoss.clips.first?.confirmedRepetitions, 3)
    }

    @MainActor
    func testSavedQueueRestartsInOrderAndHonorsCancellation() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let state = folder.appending(path: "state.json")
        let source = folder.appending(path: "input.mov")
        let store = FitnessStore(stateURL: state)
        var ids: [UUID] = []
        for offset in 0..<3 {
            try Data([1]).write(to: source)
            XCTAssertTrue(store.saveClip(file: source, station: "俯卧撑", workoutID: nil))
            let clip = try XCTUnwrap(store.clips.first)
            ids.append(clip.id)
            let target = ClipAnalysisSelection(requestedTime: 0, frameTime: 0,
                                               torso: TorsoLocation(center: CGPoint(x: 0.4, y: 0.6), span: 0.2),
                                               queuedAt: Date(timeIntervalSince1970: Double(offset)))
            XCTAssertTrue(store.enqueueAnalysis(for: clip.id, selection: target))
        }
        XCTAssertEqual(store.analyzingClip, ids[0])
        XCTAssertEqual(store.queuedAnalysisPosition(for: ids[2]), 2)
        store.suspendPendingAnalyses()
        XCTAssertNil(store.analyzingClip)
        XCTAssertNil(store.queuedAnalysisPosition(for: ids[2]))
        XCTAssertEqual(store.clips.filter { $0.pendingAnalysis != nil }.count, 3)

        let restored = FitnessStore(stateURL: state)
        restored.resumePendingAnalyses()
        restored.resumePendingAnalyses()
        XCTAssertEqual(restored.analyzingClip, ids[0])
        XCTAssertEqual(restored.queuedAnalysisPosition(for: ids[1]), 1)
        XCTAssertEqual(restored.queuedAnalysisPosition(for: ids[2]), 2)
        restored.cancelAnalysis(for: ids[0])
        XCTAssertEqual(restored.analyzingClip, ids[1])
        restored.removeClip(try XCTUnwrap(restored.clips.first { $0.id == ids[2] }))
        let result = MotionReview(start: 0, end: 2, completions: [2], visibleSamples: 9, samples: 9, interrupted: false)
        restored.suspendPendingAnalyses()
        XCTAssertTrue(restored.saveReview(result, for: ids[1]))

        let reopened = FitnessStore(stateURL: state)
        reopened.resumePendingAnalyses()
        XCTAssertNil(reopened.analyzingClip)
        XCTAssertEqual(reopened.clips.map(\.id), [ids[1], ids[0]])
        XCTAssertEqual(reopened.clips.first?.review, result)
        XCTAssertTrue(reopened.clips.allSatisfy { $0.pendingAnalysis == nil })
    }

    @MainActor
    func testLinkingImportedClipAndReopeningCannotReplaceSavedSubjectWithoutCancellation() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let state = folder.appending(path: "state.json")
        let store = FitnessStore(stateURL: state)
        let movie = folder.appending(path: "movie.mov")
        let fixture = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "squat-observed", withExtension: "mp4"))
        try FileManager.default.copyItem(at: fixture, to: movie)
        let imported = await store.saveImportedClip(file: movie, station: GymStation.rack.rawValue,
                                                     workoutID: nil, source: .owned)
        let clip = try XCTUnwrap(imported)
        let original = ClipAnalysisSelection(requestedTime: 0, frameTime: 0,
            torso: TorsoLocation(center: CGPoint(x: 0.25, y: 0.6), span: 0.2),
            queuedAt: Date(timeIntervalSince1970: 42), requestedEnd: 6.5)
        let other = ClipAnalysisSelection(requestedTime: 1, frameTime: 1,
            torso: TorsoLocation(center: CGPoint(x: 0.75, y: 0.6), span: 0.2))

        store.pauseAnalysesForBackground()
        XCTAssertTrue(store.enqueueAnalysis(for: clip.id, selection: original))
        XCTAssertTrue(store.attachClip(clip.id, to: .free))
        let draft = try XCTUnwrap(store.data.workoutDraft)
        XCTAssertFalse(store.enqueueAnalysis(for: clip.id, selection: other))
        XCTAssertEqual(store.queuedAnalysisPosition(for: clip.id), 1)
        store.suspendPendingAnalyses()
        XCTAssertNil(store.queuedAnalysisPosition(for: clip.id))
        XCTAssertFalse(store.enqueueAnalysis(for: clip.id, selection: other))
        XCTAssertEqual(store.clips.first?.pendingAnalysis, original)

        let reopened = FitnessStore(stateURL: state)
        XCTAssertFalse(reopened.enqueueAnalysis(for: clip.id, selection: other))
        XCTAssertEqual(reopened.clips.first?.workoutID, draft.id)
        XCTAssertEqual(reopened.clips.first?.pendingAnalysis, original)
        reopened.resumePendingAnalyses()
        reopened.resumePendingAnalyses()
        XCTAssertEqual(reopened.analyzingClip, clip.id)
        XCTAssertNil(reopened.queuedAnalysisPosition(for: clip.id))
        XCTAssertFalse(reopened.enqueueAnalysis(for: clip.id, selection: other))
        reopened.cancelAnalysis(for: clip.id)
        XCTAssertTrue(reopened.enqueueAnalysis(for: clip.id, selection: other))
        XCTAssertEqual(reopened.clips.first?.pendingAnalysis, other)
        reopened.cancelAnalysis(for: clip.id)
        XCTAssertNil(reopened.clips.first?.pendingAnalysis)
        XCTAssertTrue(reopened.data.workoutDraft?.sets.isEmpty == true)
    }

    @MainActor
    func testQueuedClipsAreAnalyzedInOrderAfterTrainingEnds() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = FitnessStore(stateURL: folder.appending(path: "state.json"))
        let draft = try XCTUnwrap(store.openWorkout(TrainingSession(name: "胸日"), withinPlan: false))
        let movie = folder.appending(path: "movie.mov")
        var ids: [UUID] = []
        for _ in 0..<4 {
            // Saving moves the source file into the clip library.
            try Data([1]).write(to: movie)
            XCTAssertTrue(store.saveClip(file: movie, station: "俯卧撑", workoutID: draft.id))
            ids.append(try XCTUnwrap(store.clips.first?.id))
        }
        guard Set(ids).count == 4 else { return XCTFail("The fixture must create four distinct clips") }
        let review = MotionReview(start: 0, end: 2, completions: [2], visibleSamples: 9, samples: 9, interrupted: false)
        let (barrier, release) = AsyncStream<Void>.makeStream()
        let reached = expectation(description: "Last queued clip starts")
        var started: [UUID] = []
        let running = try XCTUnwrap(store.startAnalysis(for: ids[0]) { _ in
            started.append(ids[0])
            for await _ in barrier {}
            return review
        })
        for id in ids.dropFirst() {
            XCTAssertTrue(store.enqueueAnalysis(for: id) { _ in
                started.append(id)
                if id == ids[3] { reached.fulfill() }
                return review
            })
        }
        XCTAssertFalse(store.enqueueAnalysis(for: ids[1]) { _ in review })
        XCTAssertEqual(store.queuedAnalysisPosition(for: ids[2]), 2)
        store.removeClip(try XCTUnwrap(store.clips.first { $0.id == ids[2] }))
        XCTAssertNil(store.queuedAnalysisPosition(for: ids[2]))
        XCTAssertEqual(store.queuedAnalysisPosition(for: ids[3]), 2)
        XCTAssertEqual(store.finishWorkout(draft.id)?.capturedClips, 3)
        release.finish()
        await running.value
        await fulfillment(of: [reached], timeout: 8)
        XCTAssertEqual(started, [ids[0], ids[1], ids[3]])
        XCTAssertEqual(store.clips.first { $0.id == ids[1] }?.review, review)
    }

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

    @MainActor
    private func waitUntilParked(_ activity: AnalysisActivity) async throws {
        for _ in 0..<200 {
            if activity.hasWaiter { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("后台任务没有停在下一次分析前")
    }

    @MainActor
    func testAppSwitchKeepsProgressAndDoesNotRepeatCompletedFrames() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = FitnessStore(stateURL: folder.appending(path: "state.json"))
        let source = folder.appending(path: "movie.mov")
        for _ in 0..<2 {
            try Data([1]).write(to: source)
            XCTAssertTrue(store.saveClip(file: source, station: "深蹲架", workoutID: nil))
        }
        let ids = store.clips.map(\.id)
        let review = MotionReview(start: 0, end: 2, completions: [2], visibleSamples: 9, samples: 9, interrupted: false)
        let reached = expectation(description: "完成前半段")
        let following = expectation(description: "按原顺序处理下一段")
        let (gate, release) = AsyncStream<Void>.makeStream()
        var events = [String]()
        let job = try XCTUnwrap(store.startAnalysis(for: ids[0]) { progress in
            events.append("first")
            await progress(0.5)
            reached.fulfill()
            for await _ in gate { break }
            try await store.analysisActivity.checkpoint()
            events.append("last")
            await progress(0.9)
            return review
        })
        await fulfillment(of: [reached], timeout: 4)
        store.pauseAnalysesForBackground()
        let activeTime = store.analysisActivity.activeTime
        store.pauseAnalysesForBackground()
        XCTAssertTrue(store.enqueueAnalysis(for: ids[1]) { _ in
            events.append("second")
            following.fulfill()
            return review
        })
        release.finish()
        try await waitUntilParked(store.analysisActivity)
        XCTAssertEqual(store.analysisActivity.activeTime, activeTime)
        XCTAssertEqual(store.analysisActivity.interruptions, 1)
        XCTAssertEqual(store.analyzingClip, ids[0])
        XCTAssertEqual(store.analysisProgress, 0.5)
        XCTAssertEqual(store.queuedAnalysisPosition(for: ids[1]), 1)
        XCTAssertEqual(events, ["first"])
        store.resumePendingAnalyses()
        store.resumePendingAnalyses()
        await job.value
        await fulfillment(of: [following], timeout: 4)
        XCTAssertEqual(events, ["first", "last", "second"])
        XCTAssertEqual(store.clips.first?.review, review)
        XCTAssertFalse(store.analysisActivity.hasWaiter)
    }

    @MainActor
    func testRemovingPausedClipReleasesTaskAndDoesNotStartNextInBackground() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = FitnessStore(stateURL: folder.appending(path: "state.json"))
        let source = folder.appending(path: "movie.mov")
        for _ in 0..<2 {
            try Data([1]).write(to: source)
            XCTAssertTrue(store.saveClip(file: source, station: "深蹲架", workoutID: nil))
        }
        let first = store.clips[0], second = store.clips[1]
        let review = MotionReview(start: 0, end: 2, completions: [2], visibleSamples: 9, samples: 9, interrupted: false)
        let next = expectation(description: "回到前台后才开启下一段")
        let job = try XCTUnwrap(store.startAnalysis(for: first.id) { _ in
            XCTFail("暂停时不应运行")
            return review
        })
        store.pauseAnalysesForBackground()
        XCTAssertTrue(store.enqueueAnalysis(for: second.id) { _ in next.fulfill(); return review })
        try await waitUntilParked(store.analysisActivity)
        store.removeClip(first)
        await job.value
        XCTAssertFalse(store.analysisActivity.hasWaiter)
        XCTAssertNil(store.analyzingClip)
        XCTAssertEqual(store.queuedAnalysisPosition(for: second.id), 1)
        store.resumePendingAnalyses()
        await fulfillment(of: [next], timeout: 4)
        XCTAssertFalse(store.clips.contains { $0.id == first.id })
    }

    @MainActor
    func testMemoryPressureDropsPausedBuffersButRetainsSelectedSubject() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = FitnessStore(stateURL: folder.appending(path: "state.json"))
        let source = folder.appending(path: "movie.mov")
        try Data([1]).write(to: source)
        XCTAssertTrue(store.saveClip(file: source, station: "深蹲架", workoutID: nil))
        let id = try XCTUnwrap(store.clips.first?.id)
        let selection = ClipAnalysisSelection(requestedTime: 1, frameTime: 1,
            torso: TorsoLocation(center: CGPoint(x: 0.25, y: 0.6), span: 0.25))
        XCTAssertTrue(store.enqueueAnalysis(for: id, selection: selection))
        store.pauseAnalysesForBackground()
        try await waitUntilParked(store.analysisActivity)
        store.suspendPendingAnalyses()
        XCTAssertNil(store.analyzingClip)
        XCTAssertEqual(store.clips.first?.pendingAnalysis, selection)
        store.resumePendingAnalyses()
        XCTAssertEqual(store.analyzingClip, id)
        store.cancelAnalysis(for: id)
    }
}
