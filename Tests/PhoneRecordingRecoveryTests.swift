import AVFoundation
import XCTest
@testable import Fitness

final class PhoneRecordingRecoveryTests: XCTestCase {
    @MainActor
    func testRelaunchRepairsInterruptedMovieAndLinksItOnceToOriginalReport() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let state = root.appending(path: "state.json")
        let store = FitnessStore(stateURL: state)
        let draft = try XCTUnwrap(store.openWorkout(TrainingSession(name: "腿日"), withinPlan: false))
        let movie = try XCTUnwrap(store.reservePhoneClip(station: GymStation.rack.rawValue, workoutID: draft.id))
        let fixture = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "phone-interrupted", withExtension: "mov"))
        try FileManager.default.copyItem(at: fixture, to: movie)
        await store.recoverPendingPhoneClips()
        XCTAssertTrue(store.clips.isEmpty, "正在录制的片段须等待相机交还文件")
        XCTAssertTrue(store.addSet(SetRecord(exercise: "深蹲", reps: 6, kilograms: nil), to: draft.id, exerciseIndex: 0))
        let log = try XCTUnwrap(store.finishWorkout(draft.id))
        XCTAssertEqual(log.capturedClips, 0)
        XCTAssertTrue(store.addPost(text: "训练日记", workout: log))
        let second = try XCTUnwrap(store.openWorkout(TrainingSession(name: "背日"), withinPlan: false))

        let reopened = FitnessStore(stateURL: state)
        let prefix = try XCTUnwrap(PhoneRecordingFile.completePrefix(of: movie))
        await reopened.recoverPendingPhoneClips()
        await reopened.recoverPendingPhoneClips()
        XCTAssertEqual(reopened.clips.count, 1)
        let clip = try XCTUnwrap(reopened.clips.first)
        XCTAssertEqual(clip.workoutID, draft.id)
        XCTAssertEqual(clip.source, .phone)
        XCTAssertEqual(reopened.data.workoutDraft?.id, second.id)
        XCTAssertTrue(reopened.pendingPhoneClips(for: nil).isEmpty)
        XCTAssertEqual(reopened.data.logs.first?.capturedClips, 1)
        XCTAssertEqual(reopened.data.posts.first?.workout?.capturedClips, 1)
        let file = reopened.clipURL(clip)
        XCTAssertEqual(try Data(contentsOf: file).count, Int(prefix))
        let asset = AVURLAsset(url: file)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertTrue(tracks.isEmpty)
        let actual = try await AVAssetImageGenerator(asset: asset).image(at: CMTime(seconds: 1.5, preferredTimescale: 600))
        XCTAssertGreaterThan(actual.image.height, 0)
        let again = FitnessStore(stateURL: state)
        XCTAssertEqual(again.clips.map(\.id), [clip.id])
        again.removeWorkout(draft.id, includingRecordings: true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    @MainActor
    func testNormalFinishKeepsAllBytesAndFailedIndexWriteCanBeRetried() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let state = root.appending(path: "state.json")
        let store = FitnessStore(stateURL: state)
        let movie = try XCTUnwrap(store.reservePhoneClip(station: GymStation.bench.rawValue, workoutID: nil))
        let fixture = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "bench-observed", withExtension: "mp4"))
        let original = try Data(contentsOf: fixture)
        try original.write(to: movie)
        let backup = root.appending(path: "saved-state")
        try FileManager.default.moveItem(at: state, to: backup)
        try FileManager.default.createDirectory(at: state, withIntermediateDirectories: false)
        let failed = await store.finishPhoneClip(at: movie)
        XCTAssertNil(failed)
        XCTAssertEqual(try Data(contentsOf: movie), original)
        try FileManager.default.removeItem(at: state)
        try FileManager.default.moveItem(at: backup, to: state)
        let retry = FitnessStore(stateURL: state)
        await retry.recoverPendingPhoneClips()
        XCTAssertEqual(retry.clips.count, 1)
        XCTAssertNil(retry.clips.first?.workoutID)
        XCTAssertEqual(try Data(contentsOf: movie), original)
    }

    @MainActor
    func testIncompleteDataCanBeRemovedWithoutRevivingItOnRestart() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let state = root.appending(path: "state.json")
        let store = FitnessStore(stateURL: state)
        let bad = try XCTUnwrap(store.reservePhoneClip(station: "卧推凳", workoutID: nil))
        try Data([0, 1, 2, 3]).write(to: bad)
        let missing = try XCTUnwrap(store.reservePhoneClip(station: "深蹲架", workoutID: nil))
        let again = FitnessStore(stateURL: state)
        await again.recoverPendingPhoneClips()
        XCTAssertTrue(again.clips.isEmpty)
        XCTAssertEqual(again.pendingPhoneClips(for: nil).map { again.clipURL($0) }, [bad])
        XCTAssertFalse(FileManager.default.fileExists(atPath: missing.path))
        let item = try XCTUnwrap(again.pendingPhoneClips(for: nil).first)
        again.removeClip(item)
        XCTAssertFalse(FileManager.default.fileExists(atPath: bad.path))
        XCTAssertTrue(FitnessStore(stateURL: state).pendingPhoneClips(for: nil).isEmpty)
    }

    @MainActor
    func testMovieWithHeadersButUndecodableSamplesStaysAvailableForRecovery() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FitnessStore(stateURL: root.appending(path: "state.json"))
        let file = try XCTUnwrap(store.reservePhoneClip(station: "深蹲架", workoutID: nil))
        let sample = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "phone-interrupted", withExtension: "mov"))
        var data = try Data(contentsOf: sample)
        var offset = 0
        while offset + 8 <= data.count {
            let length = data[offset..<offset+4].reduce(0) { $0 * 256 + Int($1) }
            XCTAssertGreaterThanOrEqual(length, 8)
            guard length >= 8 else { return }
            let end = min(offset + length, data.count)
            if String(decoding: data[offset+4..<offset+8], as: UTF8.self) == "mdat" {
                data.resetBytes(in: offset+8..<end)
            }
            offset = end
        }
        try data.write(to: file)
        let recovered = await store.finishPhoneClip(at: file)
        XCTAssertNil(recovered)
        XCTAssertTrue(store.clips.isEmpty)
        XCTAssertEqual(store.pendingPhoneClips(for: nil).count, 1)
        XCTAssertEqual(try Data(contentsOf: file), data)
    }
}
