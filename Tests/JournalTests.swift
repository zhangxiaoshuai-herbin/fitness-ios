import XCTest
@testable import Fitness

final class JournalTests: XCTestCase {
    @MainActor
    func testDeletingTrainingCanKeepOrEraseOnlyItsRecordings() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "state.json")
        let store = FitnessStore(stateURL: url)
        store.skipOnboarding()

        func record(_ name: String, clips: Int) throws -> WorkoutLog {
            let draft = try XCTUnwrap(store.openWorkout(TrainingSession(name: name), withinPlan: false))
            for _ in 0..<clips {
                let incoming = folder.appending(path: UUID().uuidString + ".mov")
                try Data([1]).write(to: incoming)
                XCTAssertTrue(store.saveClip(file: incoming, station: "卧推凳", workoutID: draft.id))
            }
            return try XCTUnwrap(store.finishWorkout(draft.id))
        }

        let keep = try record("保留录像", clips: 1)
        let erase = try record("删除录像", clips: 2)
        let keptClip = try XCTUnwrap(store.clips.first { $0.workoutID == keep.id })
        let erasedClips = store.clips.filter { $0.workoutID == erase.id }
        XCTAssertEqual(erasedClips.count, 2)
        XCTAssertTrue(store.addPost(text: "训练心得", workout: erase))
        XCTAssertEqual(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)

        let active = try XCTUnwrap(store.startAnalysis(for: erasedClips[0].id) { _ in
            try await Task.sleep(for: .seconds(240))
            throw CancellationError()
        })
        XCTAssertTrue(store.enqueueAnalysis(for: erasedClips[1].id) { _ in throw CancellationError() })
        store.removeWorkout(keep.id)
        store.removeWorkout(erase.id, includingRecordings: true)
        await active.value

        let reopened = FitnessStore(stateURL: url)
        XCTAssertTrue(reopened.data.logs.isEmpty)
        XCTAssertEqual(reopened.clips.map(\.id), [keptClip.id])
        XCTAssertEqual(reopened.data.posts.first?.text, "训练心得")
        XCTAssertNil(reopened.data.posts.first?.workout)
        XCTAssertNil(store.analyzingClip)
        XCTAssertNil(store.queuedAnalysisPosition(for: erasedClips[1].id))
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.clipURL(keptClip).path))
        XCTAssertTrue(erasedClips.allSatisfy { !FileManager.default.fileExists(atPath: store.clipURL($0).path) })
    }

    @MainActor
    func testResetRemovesPrivateMediaAndReturnsToOnboarding() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "state.json")
        let store = FitnessStore(stateURL: url)
        store.skipOnboarding()
        XCTAssertTrue(store.addPost(text: "test", photo: Data([1])))
        let post = try XCTUnwrap(store.data.posts.first)
        let file = folder.appending(path: "video.mov")
        try Data([2]).write(to: file)
        XCTAssertTrue(store.saveClip(file: file, station: "卧推凳", workoutID: nil))
        let clip = try XCTUnwrap(store.clips.first)
        XCTAssertTrue(store.resetLocalData())
        let reopened = FitnessStore(stateURL: url)
        XCTAssertFalse(reopened.data.didDismissOnboarding)
        XCTAssertTrue(reopened.data.posts.isEmpty)
        XCTAssertTrue(reopened.clips.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.photoURL(for: post).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.clipURL(clip).path))
    }
    @MainActor
    func testWorkoutClipIsPrivatePersistentAndDeletable() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "state.json")
        let incoming = folder.appending(path: "incoming.mov")
        let bytes = Data([1, 2, 3])
        try bytes.write(to: incoming)
        let id = UUID()
        let store = FitnessStore(stateURL: url)
        XCTAssertTrue(store.saveClip(file: incoming, station: "深蹲架", workoutID: id))
        let reopened = FitnessStore(stateURL: url)
        let clip = try XCTUnwrap(reopened.clips.first)
        XCTAssertEqual(clip.workoutID, id)
        XCTAssertEqual(try Data(contentsOf: reopened.clipURL(clip)), bytes)
        reopened.removeClip(clip)
        XCTAssertFalse(FileManager.default.fileExists(atPath: reopened.clipURL(clip).path))
        XCTAssertTrue(FitnessStore(stateURL: url).clips.isEmpty)
    }
    @MainActor
    func testPhotoOnlyPostSurvivesRestartAndDeletesAssociatedFile() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "state.json")
        let store = FitnessStore(stateURL: url)
        let bytes = Data([0xff, 0xd8, 0xff, 0xd9])
        XCTAssertFalse(store.addPost(text: " "))
        XCTAssertTrue(store.addPost(text: "", photo: bytes))
        let reopened = FitnessStore(stateURL: url)
        let post = try XCTUnwrap(reopened.data.posts.first)
        XCTAssertEqual(post.hasPhoto, true)
        let file = reopened.photoURL(for: post)
        XCTAssertEqual(try Data(contentsOf: file), bytes)
        reopened.removePost(post.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertTrue(FitnessStore(stateURL: url).data.posts.isEmpty)
    }
}
