import XCTest
@testable import Fitness

final class ClipFileExportTests: XCTestCase {
    private func fixture(_ name: String, ext: String = "mp4") throws -> Data {
        let file = try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: ext))
        return try Data(contentsOf: file)
    }

    @MainActor
    private func save(_ bytes: Data, in store: FitnessStore, root: URL) throws -> TrainingClip {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let input = root.appending(path: "input.mov")
        try bytes.write(to: input)
        XCTAssertTrue(store.saveClip(file: input, station: GymStation.bench.rawValue, workoutID: nil))
        return try XCTUnwrap(store.clips.first)
    }

    @MainActor
    private func expectRefusal(_ clip: TrainingClip, in store: FitnessStore) async {
        do {
            _ = try await ClipFileExport.prepare(clip, in: store)
            XCTFail("This recording must not be handed to Files")
        } catch {}
    }

    @MainActor
    func testPreparingCopyLeavesMovieInLibraryAndDoesNotExposePrivateIDInName() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let store = FitnessStore(stateURL: root.appending(path: "state.json"))
        let bytes = try fixture("bench-observed")
        let clip = try save(bytes, in: store, root: root)
        let original = store.clipURL(clip)
        let item = try await ClipFileExport.prepare(clip, in: store)
        XCTAssertTrue(item.filename.hasPrefix("训练录像-"))
        XCTAssertFalse(item.filename.contains(clip.id.uuidString))
        XCTAssertFalse(item.filename.contains(clip.station))
        XCTAssertTrue(store.confirmRepetitions(3, for: clip.id))
        XCTAssertEqual(try item.checkedURL(), original)
        XCTAssertEqual(try Data(contentsOf: original), bytes)
        XCTAssertEqual(try files.contentsOfDirectory(atPath: original.deletingLastPathComponent().path),
                       [original.lastPathComponent])
        // Even if the bytes remain accessible, a deleted library entry is not an export ticket.
        store.removeClip(clip)
        try bytes.write(to: original)
        XCTAssertThrowsError(try item.checkedURL())
        await expectRefusal(clip, in: store)
    }

    @MainActor
    func testUnfinishedMovieAndStaleOwnerAreRejectedAndCancellationKeepsOriginal() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let store = FitnessStore(stateURL: root.appending(path: "state.json"))
        let original = try XCTUnwrap(store.reservePhoneClip(station: GymStation.bench.rawValue, workoutID: nil))
        let ticket = try XCTUnwrap(store.pendingPhoneClips(for: nil).first)
        let bytes = try fixture("bench-observed")
        try bytes.write(to: original)
        let discard = ClipLibrary.Removal(clip: ticket, pending: true)
        XCTAssertFalse(discard.removeIfUnchanged(in: store))
        await expectRefusal(ticket, in: store)
        let saved = await store.finishPhoneClip(at: original)
        let clip = try XCTUnwrap(saved)
        XCTAssertEqual(clip, ticket)
        XCTAssertFalse(discard.removeIfUnchanged(in: store))
        XCTAssertEqual(store.clips, [clip])
        let remove = ClipLibrary.Removal(clip: clip, pending: false)
        let item = try await ClipFileExport.prepare(clip, in: store)
        XCTAssertTrue(store.attachClip(clip.id, to: .free))
        XCTAssertFalse(remove.removeIfUnchanged(in: store))
        XCTAssertThrowsError(try item.checkedURL())
        await expectRefusal(clip, in: store)
        let current = try XCTUnwrap(store.clips.first)
        let task = Task { @MainActor in try await ClipFileExport.prepare(current, in: store) }
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("A cancelled check must not open Files")
        } catch is CancellationError {}
        XCTAssertEqual(try Data(contentsOf: original), bytes)
        XCTAssertTrue(ClipLibrary.Removal(clip: current, pending: false).removeIfUnchanged(in: store))
        XCTAssertFalse(files.fileExists(atPath: original.path))
    }

    @MainActor
    func testFilesCannotReceiveSwappedMovieEvenWithSameLengthOrFollowASymlink() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let store = FitnessStore(stateURL: root.appending(path: "state.json"))
        let bytes = try fixture("bench-observed")
        let clip = try save(bytes, in: store, root: root)
        let original = store.clipURL(clip)
        let item = try await ClipFileExport.prepare(clip, in: store)
        let other = root.appending(path: "other.mov")
        // The file number and byte count alone cannot prove the movie is still safe.
        let writer = try FileHandle(forWritingTo: original)
        try writer.write(contentsOf: Data(repeating: 0, count: bytes.count))
        try writer.close()
        XCTAssertEqual(try item.checkedURL(), original)
        do {
            _ = try await item.urlForCopy()
            XCTFail("The movie must be checked again when the system requests a copy")
        } catch {}
        let restore = try FileHandle(forWritingTo: original)
        try restore.write(contentsOf: bytes)
        try restore.close()
        XCTAssertEqual(try item.checkedURL(), original)
        try files.moveItem(at: original, to: other)
        XCTAssertThrowsError(try item.checkedURL())
        try bytes.write(to: original)
        XCTAssertThrowsError(try item.checkedURL())
        try files.removeItem(at: original)
        try files.createSymbolicLink(at: original, withDestinationURL: other)
        await expectRefusal(clip, in: store)
        XCTAssertEqual(try Data(contentsOf: other), bytes)
    }

    @MainActor
    func testRejectsAudioMissingFramesAndPartialMoviesWithoutRepairingOrDeletingThem() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let store = FitnessStore(stateURL: root.appending(path: "state.json"))
        let samples = [try fixture("camera-import"), try fixture("phone-interrupted", ext: "mov"), Data([1, 2, 3])]
        for bytes in samples {
            let clip = try save(bytes, in: store, root: root)
            await expectRefusal(clip, in: store)
            XCTAssertEqual(try Data(contentsOf: store.clipURL(clip)), bytes)
        }
        XCTAssertEqual(store.clips.count, samples.count)
    }
}
