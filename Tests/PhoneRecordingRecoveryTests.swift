import AVFoundation
import XCTest
@testable import Fitness

final class PhoneRecordingRecoveryTests: XCTestCase {
    @MainActor
    func testMissingOrCorruptIndexCannotEraseUnidentifiedPhotosOrRecordings() async throws {
        let files = FileManager.default
        for media in ["Clips", "PostPhotos", "both"] {
            let root = files.temporaryDirectory.appending(path: UUID().uuidString)
            defer { try? files.removeItem(at: root) }
            let state = root.appending(path: "state.json")
            let store = FitnessStore(stateURL: state)
            store.skipOnboarding()
            let bytes = Data([1, 2, 3, 4])
            var originals: [URL] = []
            if media != "PostPhotos" {
                let input = root.appending(path: "clip.mov")
                try bytes.write(to: input)
                XCTAssertTrue(store.saveClip(file: input, station: "深蹲架", workoutID: nil))
                originals.append(store.clipURL(try XCTUnwrap(store.clips.first)))
            }
            if media != "Clips" {
                XCTAssertTrue(store.addPost(text: "练后记录", photo: bytes))
                originals.append(store.photoURL(for: try XCTUnwrap(store.data.posts.first)))
            }
            let good = try Data(contentsOf: state)
            try files.removeItem(at: state)
            for broken in [false, true] {
                let corrupt = Data("bad index".utf8)
                if broken { try corrupt.write(to: state) }
                let reopened = FitnessStore(stateURL: state)
                XCTAssertNotNil(reopened.storageError)
                XCTAssertTrue(reopened.clips.isEmpty)
                XCTAssertTrue(reopened.data.posts.isEmpty)
                XCTAssertFalse(reopened.resetLocalData())
                reopened.skipOnboarding()
                XCTAssertFalse(reopened.data.didDismissOnboarding)
                for original in originals { XCTAssertEqual(try Data(contentsOf: original), bytes) }
                if broken { XCTAssertEqual(try Data(contentsOf: state), corrupt) }
                else { XCTAssertFalse(files.fileExists(atPath: state.path)) }
            }
            try good.write(to: state)
            let restored = FitnessStore(stateURL: state)
            XCTAssertNil(restored.storageError)
            XCTAssertEqual(restored.clips.map(\.id), store.clips.map(\.id))
            XCTAssertEqual(restored.data.posts.map(\.id), store.data.posts.map(\.id))
            XCTAssertTrue(restored.resetLocalData())
            for original in originals { XCTAssertFalse(files.fileExists(atPath: original.path)) }
            let cleared = FitnessStore(stateURL: state)
            XCTAssertNil(cleared.storageError)
            cleared.skipOnboarding()
            XCTAssertTrue(cleared.data.didDismissOnboarding)
        }
    }

    @MainActor
    func testFreshInstallWithEmptyMediaDirectoriesAllowsRecording() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        for dir in ["Clips", "PostPhotos"] {
            try FileManager.default.createDirectory(at: root.appending(path: dir), withIntermediateDirectories: true)
        }
        let store = FitnessStore(stateURL: root.appending(path: "state.json"))
        XCTAssertNil(store.storageError)
        XCTAssertNotNil(store.reservePhoneClip(station: "深蹲架", workoutID: nil))
    }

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
    func testClosedOrDiscardedWorkoutCannotClaimANewCameraReservation() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let state = root.appending(path: "state.json")
        let store = FitnessStore(stateURL: state)
        let old = try XCTUnwrap(store.openWorkout(TrainingSession(name: "腿日"), withinPlan: false))
        XCTAssertTrue(store.addSet(SetRecord(exercise: "深蹲", reps: 6, kilograms: nil), to: old.id, exerciseIndex: 0))
        XCTAssertNotNil(store.finishWorkout(old.id))
        XCTAssertNil(store.reservePhoneClip(station: "深蹲架", workoutID: old.id))
        let discarded = try XCTUnwrap(store.openWorkout(TrainingSession(name: "背日"), withinPlan: false))
        XCTAssertTrue(store.discardWorkout(discarded.id))
        let current = try XCTUnwrap(store.openWorkout(TrainingSession(name: "胸日"), withinPlan: false))
        XCTAssertNil(store.reservePhoneClip(station: "深蹲架", workoutID: discarded.id))
        XCTAssertNil(store.reservePhoneClip(station: "深蹲架", workoutID: old.id))
        XCTAssertNotNil(store.storageError)
        XCTAssertTrue(store.busyPhoneClips.isEmpty)
        XCTAssertTrue(FitnessStore(stateURL: state).pendingPhoneClips(for: nil).isEmpty)
        XCTAssertNotNil(store.reservePhoneClip(station: "卧推凳", workoutID: current.id))
        XCTAssertEqual(store.pendingPhoneClips(for: nil).map(\.workoutID), [current.id])
    }

    func testOpenEndedAndRewrittenMediaLengthsCannotHideMissingSamples() throws {
        let sample = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "phone-interrupted", withExtension: "mov"))
        let original = try Data(contentsOf: sample)
        let prefix = try XCTUnwrap(PhoneRecordingFile.completePrefix(of: sample))
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".mov")
        defer { try? FileManager.default.removeItem(at: file) }
        for complete in [true, false] {
            let body = Data(original.prefix(complete ? Int(prefix) : original.count))
            let type = try XCTUnwrap(body.range(of: Data("mdat".utf8), options: .backwards))
            let box = type.lowerBound - 4
            for length in [0, body.count - box] {
                var copy = body
                var size = UInt32(length).bigEndian
                withUnsafeBytes(of: &size) { copy.replaceSubrange(box..<box+4, with: $0) }
                try copy.write(to: file)
                let cut = try PhoneRecordingFile.completePrefix(of: file)
                if complete { XCTAssertNil(cut, "A legal size-zero mdat must keep every frame") }
                else { XCTAssertEqual(cut, prefix) }
                XCTAssertEqual(try Data(contentsOf: file), copy)
            }
        }
    }

    func testUnrecognizedFragmentOffsetsAndInvalidRunCountsAreNeverGuessed() throws {
        let sample = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "phone-interrupted", withExtension: "mov"))
        var original = try Data(contentsOf: sample)
        let type = try XCTUnwrap(original.range(of: Data("mdat".utf8), options: .backwards))
        original.resetBytes(in: type.lowerBound-4..<type.lowerBound)
        let run = try XCTUnwrap(original.range(of: Data("trun".utf8), options: .backwards))
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".mov")
        defer { try? FileManager.default.removeItem(at: file) }
        for offset in [4, 8] { // sample count, data offset
            var copy = original
            let start = run.upperBound + offset
            copy.replaceSubrange(start..<start+4, with: [255, 255, 255, 255])
            try copy.write(to: file)
            XCTAssertNil(try PhoneRecordingFile.completePrefix(of: file))
            XCTAssertEqual(try Data(contentsOf: file), copy)
        }
    }

    @MainActor
    func testOpenEndedInterruptedCameraMovieRestoresOnlyPlayableFragmentsOnce() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let state = root.appending(path: "state.json")
        let store = FitnessStore(stateURL: state)
        let movie = try XCTUnwrap(store.reservePhoneClip(station: "深蹲架", workoutID: nil))
        let sample = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "phone-interrupted", withExtension: "mov"))
        var data = try Data(contentsOf: sample)
        let prefix = try XCTUnwrap(PhoneRecordingFile.completePrefix(of: sample))
        let type = try XCTUnwrap(data.range(of: Data("mdat".utf8), options: .backwards))
        data.resetBytes(in: type.lowerBound-4..<type.lowerBound)
        try data.write(to: movie)

        let reopened = FitnessStore(stateURL: state)
        await reopened.recoverPendingPhoneClips()
        await reopened.recoverPendingPhoneClips()
        XCTAssertEqual(reopened.clips.count, 1)
        XCTAssertTrue(reopened.pendingPhoneClips(for: nil).isEmpty)
        XCTAssertEqual(try Data(contentsOf: movie), Data(data.prefix(Int(prefix))))
        try await PhoneRecordingFile.requireDecodableSilentVideo(at: movie)
        XCTAssertEqual(FitnessStore(stateURL: state).clips.map(\.id), reopened.clips.map(\.id))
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
