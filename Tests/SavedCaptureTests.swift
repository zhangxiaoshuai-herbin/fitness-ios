import XCTest
@testable import Fitness

final class SavedCaptureTests: XCTestCase {
    func testDirectReviewIsLocalToOneFreshWorkoutRecording() {
        let photo = UUID()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let reader = ClipPreviewReader(url: url, station: GymStation.rack.rawValue)
        let clip = TrainingClip(station: GymStation.rack.rawValue, workoutID: UUID(), source: .phone)
        var saved = CaptureReceipt(clip, preview: reader, directPhotoID: photo)
        XCTAssertEqual(saved.directPhotoID, photo)
        saved.continueCapturing()
        XCTAssertNil(saved.directPhotoID)
        XCTAssertNil(CaptureReceipt(clip, preview: reader).directPhotoID)
        XCTAssertNil(CaptureReceipt(clip, directPhotoID: photo).directPhotoID)
        XCTAssertNil(CaptureReceipt(clip, offerSelection: false, preview: reader, directPhotoID: photo).directPhotoID)
        for other in [TrainingClip(station: clip.station, workoutID: clip.workoutID, source: .gym),
                      TrainingClip(station: clip.station, source: .phone),
                      TrainingClip(station: GymStation.legPress.rawValue, workoutID: clip.workoutID, source: .phone)] {
            XCTAssertNil(CaptureReceipt(other, preview: reader, directPhotoID: photo).directPhotoID)
        }
        var counted = clip
        counted.confirmedRepetitions = 4
        XCTAssertNil(CaptureReceipt(counted, preview: reader, directPhotoID: photo).directPhotoID)
    }

    @MainActor
    func testEachPickerUsesItsOwnVerifiedOriginalOrTheNewlyRepairedMovie() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = FitnessStore(stateURL: folder.appending(path: "state.json"))
        let station = GymStation.rack.rawValue
        func reserve(_ name: String, _ ext: String) throws -> URL {
            let file = try XCTUnwrap(store.reservePhoneClip(station: station, workoutID: nil))
            let source = try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: ext))
            try FileManager.default.copyItem(at: source, to: file)
            return file
        }
        let first = try reserve("squat-observed", "mp4")
        let reader = ClipPreviewReader(url: first, station: station)
        let saved = await store.finishPhoneClip(at: first, preview: reader)
        let clip = try XCTUnwrap(saved)
        let verified = await reader.verifiedOriginal
        XCTAssertTrue(verified)
        var page = CaptureReceipt(clip, preview: reader)
        XCTAssertTrue(page.preview === reader)
        let still = try await reader.decode(at: 0)
        XCTAssertTrue(still.people.isEmpty)
        page.continueCapturing()
        XCTAssertNil(page.preview)

        let second = try reserve("phone-interrupted", "mov")
        XCTAssertFalse(reader.matches(url: second, station: station))
        XCTAssertFalse(reader.matches(url: first, station: GymStation.pushup.rawValue))
        let prefix = try XCTUnwrap(PhoneRecordingFile.completePrefix(of: second))
        let repairedReader = ClipPreviewReader(url: second, station: station)
        let savedAgain = await store.finishPhoneClip(at: second, preview: repairedReader)
        XCTAssertNotNil(savedAgain)
        let openedOriginal = await repairedReader.verifiedOriginal
        XCTAssertFalse(openedOriginal)
        XCTAssertEqual(UInt64(try Data(contentsOf: second).count), prefix)
        let repaired = try await repairedReader.decode(at: 0)
        XCTAssertTrue(repaired.people.isEmpty)
        XCTAssertEqual(store.clips.count, 2)
        XCTAssertTrue(store.clips.allSatisfy { $0.pendingAnalysis == nil && $0.review == nil })
    }

    func testExplicitSaveOnlyOffersSupportedUnreviewedClips() {
        for source in CaptureSource.allCases {
            for station in GymStation.allCases {
                let clip = TrainingClip(station: station.rawValue, workoutID: UUID(), source: source)
                XCTAssertTrue(CaptureReceipt(clip).reviewing, "\(source) · \(station)")
                XCTAssertFalse(CaptureReceipt(clip, offerSelection: false).reviewing)
            }
            let generic = TrainingClip(station: ImportedExercise.other.station, workoutID: nil, source: source)
            XCTAssertFalse(CaptureReceipt(generic).reviewing)
        }
        var known = TrainingClip(station: GymStation.rack.rawValue, workoutID: nil)
        known.analysisFailure = .choosePerson
        XCTAssertFalse(CaptureReceipt(known).reviewing)
        known.analysisFailure = nil
        known.confirmedRepetitions = 0
        XCTAssertFalse(CaptureReceipt(known).reviewing)
        known.confirmedRepetitions = nil
        known.pendingAnalysis = ClipAnalysisSelection(requestedTime: 0, frameTime: 0,
            torso: TorsoLocation(center: .zero, span: 0.2))
        XCTAssertFalse(CaptureReceipt(known).reviewing)
        known.pendingAnalysis = nil
        known.review = MotionReview(start: 0, end: 1, completions: [], visibleSamples: 8, samples: 8, interrupted: false)
        XCTAssertFalse(CaptureReceipt(known).reviewing)
    }

    func testLegPressReceiptCanBeSkippedWithoutStartingOrChangingAnExistingReview() {
        for source in CaptureSource.allCases {
            var clip = TrainingClip(station: GymStation.legPress.rawValue, workoutID: nil, source: source)
            var receipt = CaptureReceipt(clip)
            XCTAssertTrue(receipt.reviewing)
            receipt.continueCapturing()
            XCTAssertFalse(receipt.reviewing)
            XCTAssertEqual(receipt.recording(in: [clip]), clip)
            XCTAssertNil(clip.pendingAnalysis)
            clip.confirmedRepetitions = 7
            XCTAssertFalse(CaptureReceipt(clip).reviewing)
            clip.confirmedRepetitions = nil
            clip.review = MotionReview(start: 0, end: 4, completions: [3.5], visibleSamples: 32,
                                       samples: 32, interrupted: false)
            XCTAssertFalse(CaptureReceipt(clip).reviewing)
            XCTAssertNil(clip.suggestedCount)
        }
    }

    @MainActor
    func testReturnToCameraDoesNotSelectARecoveredRecordingOrCreateAnAnalysis() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let state = folder.appending(path: "state.json")
        let store = FitnessStore(stateURL: state)
        let source = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "squat-observed", withExtension: "mp4"))
        let draft = try XCTUnwrap(store.openWorkout(TrainingSession(name: "试练"), withinPlan: false))
        func reserve() throws -> URL {
            let file = try XCTUnwrap(store.reservePhoneClip(station: GymStation.rack.rawValue, workoutID: draft.id))
            try FileManager.default.copyItem(at: source, to: file)
            return file
        }
        let earlier = try reserve()
        let later = try reserve()
        let saved = await store.finishPhoneClip(at: later)
        let second = try XCTUnwrap(saved)
        var page = CaptureReceipt(second)
        XCTAssertTrue(page.reviewing)
        let restored = await store.finishPhoneClip(at: earlier)
        let first = try XCTUnwrap(restored)
        XCTAssertNotEqual(first.id, second.id)
        XCTAssertEqual(page.recording(in: store.clips)?.id, second.id)
        let duplicate = await store.finishPhoneClip(at: later)
        XCTAssertNil(duplicate)
        page.continueCapturing()
        XCTAssertFalse(page.reviewing)
        XCTAssertEqual(page.recording(in: store.clips)?.id, second.id)
        XCTAssertNil(page.recording(in: [first]))
        let reopened = FitnessStore(stateURL: state)
        XCTAssertEqual(Set(reopened.clips.map(\.id)), [first.id, second.id])
        XCTAssertTrue(reopened.clips.allSatisfy { $0.pendingAnalysis == nil && $0.confirmedRepetitions == nil })
        XCTAssertNil(reopened.analyzingClip)
        XCTAssertTrue(reopened.data.workoutDraft?.sets.isEmpty == true)
        XCTAssertTrue(reopened.pendingPhoneClips(for: nil).isEmpty)
    }
}
