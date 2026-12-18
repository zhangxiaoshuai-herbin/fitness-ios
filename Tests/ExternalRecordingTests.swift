import AVFoundation
import UIKit
import WebKit
import XCTest
@testable import Fitness

final class ExternalRecordingTests: XCTestCase {
    @MainActor
    func testFailedImportReservationLeavesSilentFileAvailableForOneRetry() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let state = root.appending(path: "state.json")
        let store = FitnessStore(stateURL: state)
        let fixture = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "camera-import", withExtension: "mp4"))
        let output = try await ExternalRecording.silentMovie(from: fixture)
        defer { try? files.removeItem(at: output) }
        let bytes = try Data(contentsOf: output)
        try files.createDirectory(at: state, withIntermediateDirectories: true)
        let failed = await store.saveImportedClip(file: output, station: ImportedExercise.pushup.station,
                                                  workoutID: nil, source: .gym)
        XCTAssertNil(failed)
        XCTAssertTrue(store.clips.isEmpty)
        XCTAssertTrue(store.pendingPhoneClips(for: nil).isEmpty)
        XCTAssertEqual(try Data(contentsOf: output), bytes)
        try files.removeItem(at: state)
        let saved = await store.saveImportedClip(file: output, station: ImportedExercise.pushup.station,
                                                 workoutID: nil, source: .gym)
        let clip = try XCTUnwrap(saved)
        XCTAssertFalse(files.fileExists(atPath: output.path))
        XCTAssertEqual(FitnessStore(stateURL: state).clips, [clip])
    }

    @MainActor
    func testInterruptedExternalSaveRecoversSilentMovieOnceForItsOriginalWorkout() async throws {
        let files = FileManager.default
        let fixture = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "camera-import", withExtension: "mp4"))
        for source in [CaptureSource.gym, .owned] {
            let root = files.temporaryDirectory.appending(path: UUID().uuidString)
            defer { try? files.removeItem(at: root) }
            let state = root.appending(path: "state.json")
            let store = FitnessStore(stateURL: state)
            let draft = try XCTUnwrap(store.openWorkout(TrainingSession(name: "第一场"), withinPlan: false))
            XCTAssertTrue(store.addSet(SetRecord(exercise: "杠铃卧推", reps: 5, kilograms: 40),
                                       to: draft.id, exerciseIndex: 0))
            let output = try await ExternalRecording.silentMovie(from: fixture)
            defer { try? files.removeItem(at: output) }
            let bytes = try Data(contentsOf: output)
            let staged = await store.stageImportedClip(file: output, station: ImportedExercise.bench.station,
                                                        workoutID: draft.id, source: source)
            let ticket = try XCTUnwrap(staged)
            XCTAssertFalse(files.fileExists(atPath: output.path))
            XCTAssertTrue(store.clips.isEmpty)
            let url = store.clipURL(ticket)
            XCTAssertEqual(try Data(contentsOf: url), bytes)
            let log = try XCTUnwrap(store.finishWorkout(draft.id))
            XCTAssertEqual(log.capturedClips, 0)
            XCTAssertTrue(store.addPost(text: "训练日记", workout: log))
            let next = try XCTUnwrap(store.openWorkout(TrainingSession(name: "下一场"), withinPlan: false))

            // Simulate relaunch after the file move, then a failed final index write.
            let reopened = FitnessStore(stateURL: state)
            XCTAssertEqual(reopened.pendingPhoneClips(for: draft.id), [ticket])
            let backup = root.appending(path: "saved-state")
            try files.moveItem(at: state, to: backup)
            try files.createDirectory(at: state, withIntermediateDirectories: false)
            await reopened.recoverPendingPhoneClips()
            XCTAssertTrue(reopened.clips.isEmpty)
            XCTAssertEqual(reopened.pendingPhoneClips(for: draft.id), [ticket])
            XCTAssertEqual(try Data(contentsOf: url), bytes)
            try files.removeItem(at: state)
            try files.moveItem(at: backup, to: state)
            let retry = FitnessStore(stateURL: state)
            await retry.recoverPendingPhoneClips()
            await retry.recoverPendingPhoneClips()
            let final = FitnessStore(stateURL: state)
            XCTAssertEqual(final.clips, [ticket])
            XCTAssertEqual(final.data.logs.first?.capturedClips, 1)
            XCTAssertEqual(final.data.posts.first?.workout?.capturedClips, 1)
            XCTAssertEqual(final.data.workoutDraft?.id, next.id)
            XCTAssertTrue(final.videoReport(for: next.id).items.isEmpty)
            XCTAssertTrue(final.pendingPhoneClips(for: nil).isEmpty)
            XCTAssertEqual(try Data(contentsOf: url), bytes)
            let audio = try await AVURLAsset(url: url).loadTracks(withMediaType: .audio)
            XCTAssertTrue(audio.isEmpty)
        }
    }

    @MainActor
    func testUnsilencedExternalFileCannotEnterPendingOrBePublishedOnRecovery() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let state = root.appending(path: "state.json")
        let store = FitnessStore(stateURL: state)
        store.skipOnboarding()
        let fixture = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "camera-import", withExtension: "mp4"))
        let unsafe = root.appending(path: "raw.mp4")
        try files.copyItem(at: fixture, to: unsafe)
        let rejected = await store.saveImportedClip(file: unsafe, station: ImportedExercise.squat.station,
                                                    workoutID: nil, source: .owned)
        XCTAssertNil(rejected)
        XCTAssertTrue(files.fileExists(atPath: unsafe.path))
        XCTAssertTrue(store.pendingPhoneClips(for: nil).isEmpty)
        XCTAssertTrue(store.clips.isEmpty)
        let output = try await ExternalRecording.silentMovie(from: fixture)
        defer { try? files.removeItem(at: output) }
        let staged = await store.stageImportedClip(file: output, station: ImportedExercise.squat.station,
                                                    workoutID: nil, source: .gym)
        let ticket = try XCTUnwrap(staged)
        try Data(contentsOf: unsafe).write(to: store.clipURL(ticket))
        let retry = FitnessStore(stateURL: state)
        await retry.recoverPendingPhoneClips()
        XCTAssertTrue(retry.clips.isEmpty)
        XCTAssertEqual(retry.pendingPhoneClips(for: nil), [ticket])
        retry.removeClip(ticket)
        let cleared = FitnessStore(stateURL: state)
        XCTAssertTrue(cleared.clips.isEmpty)
        XCTAssertTrue(cleared.pendingPhoneClips(for: nil).isEmpty)
        XCTAssertFalse(files.fileExists(atPath: store.clipURL(ticket).path))
    }

    func testInvitationAcceptsOnlyOneTimeTicketsFromTheConfiguredStation() throws {
        let host = StationInvitation.host
        let path = "/#pair/" + UUID().uuidString.lowercased() + "/" + UUID().uuidString.lowercased()
        XCTAssertEqual(StationInvitation.parse("https://" + host + path)?.absoluteString, "https://" + host + path)
        let ticket = try XCTUnwrap(StationInvitation.parse("https://" + host + path))
        XCTAssertEqual(ImportedExercise.squat.captureURL(ticket).absoluteString, ticket.absoluteString + "/squat")
        XCTAssertEqual(ImportedExercise.pushup.captureURL(ticket).absoluteString, ticket.absoluteString + "/pushup")
        let legPress = try XCTUnwrap(ImportedExercise(rawValue: "腿举"))
        XCTAssertEqual(legPress.captureURL(ticket).absoluteString, ticket.absoluteString + "/legpress")
        XCTAssertEqual(legPress.cameraStation, .legPress)
        let press = TrainingClip(station: legPress.station, workoutID: nil, source: .gym)
        XCTAssertTrue(press.canAnalyze)
        XCTAssertTrue(press.isLegPress)
        XCTAssertEqual(press.station, "斜轨腿举机")
        XCTAssertNil(press.pendingAnalysis)
        for other in ["水平腿举", "单腿水平腿举", "单腿腿举", "腿举机提踵"] {
            XCTAssertNil(ImportedExercise(rawValue: other))
            XCTAssertFalse(TrainingClip(station: other, workoutID: nil, source: .owned).canAnalyze)
        }
        XCTAssertEqual(ImportedExercise.other.captureURL(ticket), ticket)
        XCTAssertNil(StationInvitation.exercise(in: ticket))
        for action in ImportedExercise.allCases where action != .other {
            let fixed = try XCTUnwrap(StationInvitation.parse(action.captureURL(ticket).absoluteString))
            XCTAssertEqual(StationInvitation.exercise(in: fixed), action)
            XCTAssertEqual(ImportedExercise.bench.captureURL(fixed), fixed)
            XCTAssertEqual(ImportedExercise.other.captureURL(fixed), fixed)
        }
        XCTAssertNil(StationInvitation.parse(ticket.absoluteString + "/squat/bench"))
        XCTAssertNil(StationInvitation.parse(ticket.absoluteString + "/"))
        for invalid in ["http://" + host + path, "https://" + host + ".example.org" + path,
                        "https://user@" + host + path, "https://" + host + ":8080" + path,
                        "https://" + host + path + "/extra", "https://" + host + "/#station",
                        "https://" + host + "/?next=x" + path, "file:///clip.mp4"] {
            XCTAssertNil(StationInvitation.parse(invalid))
        }
    }

    @MainActor
    func testWebKitRecordingIsSavedSilentAndLinkedOnlyToItsWorkout() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FitnessStore(stateURL: root.appending(path: "state.json"))
        let draft = try XCTUnwrap(store.openWorkout(TrainingSession(name: "工位试录", exercises: []), withinPlan: false))
        let fixture = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "camera-import", withExtension: "mp4"))
        let bytes = try Data(contentsOf: fixture)
        let fromCamera = AVURLAsset(url: fixture)
        let audio = try await fromCamera.loadTracks(withMediaType: .audio)
        XCTAssertFalse(audio.isEmpty)
        var sent: XCTestExpectation?
        var received: URL?
        var startupError: String?
        let delegate = StationBrowser.Coordinator(received: { url in received = url; sent?.fulfill() },
                                                  problem: { message in
            if let sent { XCTFail(message); sent.fulfill() }
            else { startupError = message }
        })
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive })
        let originalWindow = scene.keyWindow
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: .zero, configuration: configuration)
        let controller = UIViewController()
        controller.view = web
        let window = UIWindow(windowScene: scene)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        web.navigationDelegate = delegate
        defer {
            delegate.stop()
            web.navigationDelegate = nil
            web.stopLoading()
            window.isHidden = true
            originalWindow?.makeKey()
        }
        let url = try XCTUnwrap(URL(string: "https://" + StationInvitation.host + "/"))
        let html = """
        <html><body><a id="clip" download="training.mp4">保存到健身日历</a>
        </body></html>
        """
        web.loadSimulatedRequest(URLRequest(url: url), responseHTML: html)
        let clock = ContinuousClock()
        var deadline = clock.now.advanced(by: .seconds(60))
        var ready: Bool?
        var restaged = false
        // Register a local blob only after the page has committed its origin.
        // The production station creates it long after navigation, on stop.
        let prepareClip = """
        (() => {
          const link = document.getElementById('clip');
          if (document.readyState !== 'complete' || !link ||
              location.origin !== 'https://\(StationInvitation.host)') return false;
          if (!link.hasAttribute('href')) {
            const bytes = Uint8Array.from(atob('\(bytes.base64EncodedString())'), c => c.charCodeAt(0));
            link.href = URL.createObjectURL(new Blob([bytes], {type:'video/mp4'}));
          }
          return link.href.startsWith('blob:' + location.origin + '/');
        })()
        """
        while clock.now < deadline {
            if let issue = startupError {
                // A cold simulator can kill its first WebKit process. Recreate only
                // the in-memory fixture, once, before any user action or download.
                guard !restaged, issue == StationBrowser.Coordinator.disconnected else { XCTFail(issue); return }
                restaged = true
                startupError = nil
                web.loadSimulatedRequest(URLRequest(url: url), responseHTML: html)
                deadline = clock.now.advanced(by: .seconds(60))
            }
            if !web.isLoading, let value = try? await web.evaluateJavaScript(prepareClip),
               value as? Bool == true {
                ready = true; break
            }
            try await Task.sleep(for: .milliseconds(200))
        }
        _ = try XCTUnwrap(ready, startupError ?? "WebKit did not load the simulated camera page")
        XCTAssertNil(startupError)
        let delivery = expectation(description: "WebKit delivers the recording from the first-party blob")
        sent = delivery
        _ = try await web.evaluateJavaScript("document.getElementById('clip').click(); true")
        await fulfillment(of: [delivery], timeout: 30)
        let downloaded = try XCTUnwrap(received)
        defer { try? FileManager.default.removeItem(at: downloaded) }
        XCTAssertEqual(try Data(contentsOf: downloaded), bytes)
        let movie = try await ExternalRecording.silentMovie(from: downloaded)
        defer { try? FileManager.default.removeItem(at: movie) }
        let rejected = await store.saveImportedClip(file: movie, station: ImportedExercise.bench.station,
                                                    workoutID: UUID(), source: .gym)
        XCTAssertNil(rejected)
        let savedClip = await store.saveImportedClip(file: movie, station: ImportedExercise.bench.station,
                                                     workoutID: draft.id, source: .gym)
        let committed = try XCTUnwrap(savedClip)
        let log = try XCTUnwrap(store.finishWorkout(draft.id))
        let restored = FitnessStore(stateURL: root.appending(path: "state.json"))
        let clip = try XCTUnwrap(restored.clips.first)
        XCTAssertEqual(clip.id, committed.id)
        XCTAssertEqual(clip.source, .gym)
        XCTAssertTrue(clip.canAnalyze)
        XCTAssertEqual(clip.workoutID, log.id)
        XCTAssertEqual(log.capturedClips, 1)
        let saved = AVURLAsset(url: restored.clipURL(clip))
        let afterAudio = try await saved.loadTracks(withMediaType: .audio)
        let outputTracks = try await saved.loadTracks(withMediaType: .video)
        let inputTracks = try await fromCamera.loadTracks(withMediaType: .video)
        let a = try XCTUnwrap(outputTracks.first), b = try XCTUnwrap(inputTracks.first)
        let exportedTransform = try await a.load(.preferredTransform)
        let originalTransform = try await b.load(.preferredTransform)
        XCTAssertTrue(afterAudio.isEmpty)
        XCTAssertEqual(exportedTransform, originalTransform)
        let duration = try await saved.load(.duration).seconds
        XCTAssertEqual(duration, 1, accuracy: 0.1)
    }

    @MainActor
    func testLateImportDoesNotMoveToAnotherWorkoutOrReplaceAnotherRecording() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let state = root.appending(path: "state.json")
        let store = FitnessStore(stateURL: state)
        let old = try XCTUnwrap(store.openWorkout(TrainingSession(name: "上一次"), withinPlan: false))
        let input = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "camera-import", withExtension: "mp4"))
        let staged = try await ExternalRecording.silentMovie(from: input)
        defer { try? FileManager.default.removeItem(at: staged) }
        let bytes = try Data(contentsOf: staged)
        XCTAssertTrue(store.discardWorkout(old.id))
        let active = try XCTUnwrap(store.openWorkout(TrainingSession(name: "下一次"), withinPlan: false))
        XCTAssertNotEqual(old.id, active.id)
        let stale = await store.saveImportedClip(file: staged, station: ImportedExercise.pushup.station,
                                                 workoutID: old.id, source: .owned)
        XCTAssertNil(stale)
        XCTAssertTrue(store.clips.isEmpty)
        XCTAssertEqual(try Data(contentsOf: staged), bytes)

        // An import started in the library stays there even if a draft exists at save time.
        let libraryClip = await store.saveImportedClip(file: staged, station: ImportedExercise.pushup.station,
                                                       workoutID: nil, source: .owned)
        let library = try XCTUnwrap(libraryClip)
        XCTAssertNil(library.workoutID)
        XCTAssertNil(library.pendingAnalysis)
        XCTAssertNil(store.analyzingClip)
        let next = try await ExternalRecording.silentMovie(from: input)
        defer { try? FileManager.default.removeItem(at: next) }
        let newClip = await store.saveImportedClip(file: next, station: ImportedExercise.bench.station,
                                                   workoutID: active.id, source: .gym)
        let current = try XCTUnwrap(newClip)
        XCTAssertNotEqual(current.id, library.id)
        XCTAssertEqual(current.workoutID, active.id)
        XCTAssertEqual(store.clips.map(\.id), [current.id, library.id])
        let duplicate = await store.saveImportedClip(file: next, station: ImportedExercise.squat.station,
                                                     workoutID: active.id, source: .gym)
        XCTAssertNil(duplicate)
        let restored = FitnessStore(stateURL: state)
        XCTAssertEqual(restored.clips.map(\.id), [current.id, library.id])
        XCTAssertEqual(try Data(contentsOf: restored.clipURL(library)), bytes)
        XCTAssertEqual(restored.videoReport(for: active.id).items.map(\.id), [current.id])
        XCTAssertNil(restored.clips.last?.workoutID)
        XCTAssertTrue(restored.clips.allSatisfy { $0.pendingAnalysis == nil })
    }

    @MainActor
    func testTerminatedStationPromptsForANewCodeWithoutReopeningTheCamera() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: .zero, configuration: config)
        var message: String?
        let delegate = StationBrowser.Coordinator(received: { _ in XCTFail("Unexpected recording") },
                                                  problem: { message = $0 })
        delegate.webViewWebContentProcessDidTerminate(web)
        XCTAssertTrue(message?.contains("退出工位") == true)
        XCTAssertTrue(message?.contains("新二维码") == true)
        XCTAssertNil(web.url)
        XCTAssertFalse(web.isLoading)
    }

    func testCorruptRecordingIsRejectedAndOtherExerciseIsPlaybackOnly() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".mp4")
        try Data("bad input".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            let result = try await ExternalRecording.silentMovie(from: url)
            try? FileManager.default.removeItem(at: result)
            XCTFail("Corrupt video must not be imported")
        } catch {}
        let other = TrainingClip(station: ImportedExercise.other.station, workoutID: nil, source: .owned)
        XCTAssertFalse(other.canAnalyze)
    }
}
