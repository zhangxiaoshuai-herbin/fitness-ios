import XCTest
@testable import Fitness

final class JournalTests: XCTestCase {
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
