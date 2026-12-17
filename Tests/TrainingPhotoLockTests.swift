import AVFoundation
import XCTest
@testable import Fitness

#if DEBUG && targetEnvironment(simulator)
final class TrainingPhotoLockTests: XCTestCase {
    private func sample() async throws -> (TrainingAppearance, ClipPreviewReader, PoseFrame) {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "squat-observed", withExtension: "mp4"))
        let reader = ClipPreviewReader(url: url, station: GymStation.rack.rawValue)
        let image = try await reader.decode(at: 0)
        let frame = TrainingPhotoFixture.frame(image: image.image, time: image.time)
        return (try XCTUnwrap(TrainingAppearance(frame: frame, person: 0)), reader, frame)
    }

    @MainActor
    func testReferenceBelongsOnlyToThisWorkoutAndIsNeverSaved() async throws {
        let (appearance, _, _) = try await sample()
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "state.json")
        let store = FitnessStore(stateURL: file)
        let session = TrainingSession(name: "腿日")
        let draft = try XCTUnwrap(store.openWorkout(session, withinPlan: false))
        let before = try Data(contentsOf: file)
        let lock = TrainingPhotoLock(workoutID: draft.id, appearance: appearance)
        XCTAssertFalse(store.setTrainingLock(lock, for: UUID()))
        XCTAssertFalse(store.setTrainingLock(TrainingPhotoLock(workoutID: nil, appearance: appearance), for: draft.id))
        XCTAssertTrue(store.setTrainingLock(lock, for: draft.id))
        XCTAssertEqual(store.trainingLock, lock)
        XCTAssertEqual(try Data(contentsOf: file), before)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["state.json"])
        XCTAssertTrue(store.addSet(SetRecord(exercise: "杠铃背蹲", reps: 8, kilograms: nil), to: draft.id, exerciseIndex: 0))
        let reopened = FitnessStore(stateURL: file)
        XCTAssertNil(reopened.trainingLock)
        XCTAssertEqual(reopened.data.workoutDraft?.id, draft.id)
        XCTAssertEqual(store.trainingLock, lock)
        XCTAssertNotNil(store.finishWorkout(draft.id))
        XCTAssertNil(store.trainingLock)
        let second = try XCTUnwrap(store.openWorkout(session, withinPlan: false))
        XCTAssertFalse(store.setTrainingLock(lock, for: second.id))
        let replacement = TrainingPhotoLock(workoutID: second.id, appearance: appearance)
        XCTAssertTrue(store.setTrainingLock(replacement, for: second.id))
        XCTAssertTrue(store.setTrainingLock(nil, for: second.id))
        XCTAssertNil(store.trainingLock)
        XCTAssertTrue(store.setTrainingLock(replacement, for: second.id))
        XCTAssertTrue(store.discardWorkout(second.id))
        XCTAssertNil(store.trainingLock)
        let last = try XCTUnwrap(store.openWorkout(session, withinPlan: false))
        XCTAssertTrue(store.setTrainingLock(TrainingPhotoLock(workoutID: last.id, appearance: appearance), for: last.id))
        XCTAssertTrue(store.resetLocalData())
        XCTAssertNil(store.trainingLock)
    }

    func testManualSelectionAndEarlierMoviesAreNotOverwritten() async throws {
        let (appearance, reader, frame) = try await sample()
        let start = Date(timeIntervalSince1970: 100)
        let id = UUID()
        let lock = TrainingPhotoLock(workoutID: id, appearance: appearance, created: start)
        var movie = TrainingClip(date: start.addingTimeInterval(-1), station: "深蹲架", workoutID: id)
        XCTAssertFalse(lock.applies(to: movie))
        movie.date = start.addingTimeInterval(1)
        XCTAssertTrue(lock.applies(to: movie))
        movie.workoutID = nil
        XCTAssertFalse(lock.applies(to: movie))
        let standalone = TrainingPhotoLock(workoutID: nil, appearance: appearance, created: start)
        XCTAssertTrue(standalone.applies(to: movie))
        movie.confirmedRepetitions = 5
        XCTAssertFalse(standalone.applies(to: movie))
        movie.confirmedRepetitions = nil
        movie.analysisFailure = .choosePerson
        XCTAssertFalse(standalone.applies(to: movie))
        let valid = await reader.matchedPerson(appearance, in: frame, usable: [0])
        XCTAssertEqual(valid, 0)
        let invalid = await reader.matchedPerson(appearance, in: frame, usable: [])
        XCTAssertNil(invalid)
        let same = PoseFrame(image: frame.image, people: frame.people + frame.people, time: frame.time)
        let ambiguous = await reader.matchedPerson(appearance, in: same, usable: [0])
        XCTAssertNil(ambiguous)
    }
}
#endif
