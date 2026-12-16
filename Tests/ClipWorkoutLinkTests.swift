import XCTest
@testable import Fitness

final class ClipWorkoutLinkTests: XCTestCase {
    @MainActor
    private func addMovie(to store: FitnessStore, in root: URL, source: CaptureSource = .phone) async throws -> TrainingClip {
        let url = root.appending(path: UUID().uuidString + ".mov")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let movie = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "squat-observed", withExtension: "mp4"))
        try FileManager.default.copyItem(at: movie, to: url)
        if source != .phone {
            let imported = await store.saveImportedClip(file: url, station: GymStation.rack.rawValue,
                                                         workoutID: nil, source: source)
            return try XCTUnwrap(imported)
        }
        XCTAssertTrue(store.saveClip(file: url, station: GymStation.rack.rawValue, workoutID: nil))
        return try XCTUnwrap(store.clips.first)
    }

    @MainActor
    func testStartFromLibraryRetainsRawVideoAndReviewButDoesNotInventSets() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appending(path: "state.json")
        let store = FitnessStore(stateURL: file)
        let clip = try await addMovie(to: store, in: root)
        let raw = try Data(contentsOf: store.clipURL(clip))
        let review = MotionReview(start: 0, end: 10, completions: [3, 6, 9], visibleSamples: 80, samples: 80, interrupted: false)
        XCTAssertTrue(store.saveReview(review, for: clip.id))
        XCTAssertTrue(store.confirmRepetitions(3, for: clip.id))
        XCTAssertNil(store.videoSetContext(for: clip.id))
        XCTAssertTrue(store.attachClip(clip.id, to: .free))
        let draft = try XCTUnwrap(store.data.workoutDraft)
        XCTAssertFalse(draft.withinPlan)
        XCTAssertTrue(draft.sets.isEmpty)
        XCTAssertFalse(store.attachClip(clip.id, to: .existing(draft.id)))
        let reopened = FitnessStore(stateURL: file)
        let restored = try XCTUnwrap(reopened.clips.first)
        XCTAssertEqual(restored.id, clip.id)
        XCTAssertEqual(restored.workoutID, draft.id)
        XCTAssertEqual(restored.review, review)
        XCTAssertEqual(restored.confirmedRepetitions, 3)
        XCTAssertEqual(try Data(contentsOf: reopened.clipURL(restored)), raw)
        let log = try XCTUnwrap(reopened.finishWorkout(draft.id))
        XCTAssertEqual(log.capturedClips, 1)
        XCTAssertTrue(log.sets.isEmpty)
        XCTAssertFalse(reopened.attachClip(clip.id, to: .free))
        XCTAssertTrue(reopened.saveVideoSet(for: clip.id, count: 3, replacing: nil, kilograms: 35))
        XCTAssertFalse(reopened.saveVideoSet(for: clip.id, count: 3, replacing: nil, kilograms: 35))
        XCTAssertEqual(reopened.data.logs.first?.sets.count, 1)
        XCTAssertEqual(reopened.data.logs.first?.repetitions, 3)
    }

    @MainActor
    func testAttachHonorsTodaysSessionAndRejectsStaleChoicesAndMissingMedia() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FitnessStore(stateURL: root.appending(path: "state.json"))
        let now = Date.now
        let session = TrainingSession(name: "腿日", exercises: [Exercise(name: "杠铃背蹲")])
        XCTAssertTrue(store.savePlan(Plan(fixed: [Weekday.on(now): session]), on: now))
        let first = try await addMovie(to: store, in: root, source: .gym)
        let second = try await addMovie(to: store, in: root, source: .owned)
        let third = try await addMovie(to: store, in: root)
        XCTAssertFalse(store.attachClip(first.id, to: .planned(UUID()), now: now))
        XCTAssertNil(store.data.workoutDraft)
        XCTAssertTrue(store.attachClip(first.id, to: .planned(session.id), now: now))
        let draft = try XCTUnwrap(store.data.workoutDraft)
        XCTAssertTrue(draft.withinPlan)
        XCTAssertEqual(draft.plannedExercises, session.exercises)
        XCTAssertEqual(store.clips.first { $0.id == first.id }?.source, .gym)
        XCTAssertFalse(store.attachClip(second.id, to: .free))
        XCTAssertFalse(store.attachClip(second.id, to: .existing(UUID())))
        XCTAssertTrue(store.attachClip(second.id, to: .existing(draft.id)))
        XCTAssertEqual(store.data.workoutDraft, draft)
        let log = try XCTUnwrap(store.finishWorkout(draft.id, now: now))
        XCTAssertEqual(log.capturedClips, 2)
        XCTAssertTrue(log.withinPlan)
        XCTAssertFalse(store.attachClip(third.id, to: .planned(session.id), now: now))
        XCTAssertFalse(store.attachClip(third.id, to: .existing(draft.id)))
        try FileManager.default.removeItem(at: store.clipURL(third))
        XCTAssertFalse(store.attachClip(third.id, to: .free))
        XCTAssertNil(store.data.workoutDraft)
        XCTAssertEqual(store.data.logs, [log])
    }
}
