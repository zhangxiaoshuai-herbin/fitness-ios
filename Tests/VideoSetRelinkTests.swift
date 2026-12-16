import Foundation
import XCTest
@testable import Fitness

final class VideoSetRelinkTests: XCTestCase {
    private struct Fixture {
        let workoutID = UUID()
        let original: TrainingClip
        let replacement: TrainingClip
        let record: SetRecord

        init() {
            let station = GymStation.rack.rawValue
            let first = TrainingClip(station: station, workoutID: workoutID, confirmedRepetitions: 8)
            original = first
            replacement = TrainingClip(station: station, workoutID: workoutID, confirmedRepetitions: 9)
            record = SetRecord(exercise: ImportedExercise.squat.rawValue, reps: 8, kilograms: 42.5, videoClipID: first.id)
        }

        var log: WorkoutLog {
            WorkoutLog(id: workoutID, date: .now, name: "深蹲", sets: [record], withinPlan: false, capturedClips: 2)
        }
    }

    private func stateURL(_ data: AppData) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "state.json")
        try JSONEncoder().encode(data).write(to: url)
        return url
    }

    @MainActor
    func testDeletingSourceDuringTrainingRequiresAFreshExplicitChoice() throws {
        let f = Fixture()
        let draft = WorkoutDraft(id: f.workoutID, startedAt: .now, session: TrainingSession(name: "力量"),
                                 withinPlan: false, sets: [f.record])
        let file = try stateURL(AppData(workoutDraft: draft, clips: [f.original, f.replacement]))
        let store = FitnessStore(stateURL: file)
        let id = f.replacement.id
        let before = try XCTUnwrap(store.videoSetContext(for: id))
        XCTAssertFalse(before.hasReplacementChoice)
        XCTAssertFalse(before.canReplace(f.record))
        XCTAssertFalse(store.saveVideoSet(for: id, count: 9, replacing: f.record, kilograms: nil, expecting: before))
        store.removeClip(f.original)
        XCTAssertEqual(store.data.workoutDraft?.sets, [f.record])
        let current = try XCTUnwrap(store.videoSetContext(for: id))
        XCTAssertTrue(current.hasReplacementChoice)
        XCTAssertTrue(current.canReplace(f.record))
        XCTAssertNotEqual(before, current)
        // An open editor had preselected "new set" when all sets were occupied.
        XCTAssertFalse(store.saveVideoSet(for: id, count: 9, replacing: nil, kilograms: nil, expecting: before))
        XCTAssertFalse(store.saveVideoSet(for: id, count: 9, replacing: f.record, kilograms: nil, expecting: before))
        XCTAssertFalse(store.saveVideoSet(for: id, count: 9, replacing: f.record, kilograms: nil))
        XCTAssertTrue(store.saveVideoSet(for: id, count: 9, replacing: f.record, kilograms: nil, expecting: current))
        XCTAssertFalse(store.saveVideoSet(for: id, count: 9, replacing: f.record, kilograms: nil, expecting: current))
        let reopened = FitnessStore(stateURL: file)
        let sets = try XCTUnwrap(reopened.data.workoutDraft?.sets)
        XCTAssertEqual(sets.count, 1)
        XCTAssertEqual(sets.first?.id, f.record.id)
        XCTAssertEqual(sets.first?.reps, 9)
        XCTAssertEqual(sets.first?.kilograms, 42.5)
        XCTAssertEqual(sets.first?.videoClipID, id)
        XCTAssertEqual(reopened.videoSetContext(for: id)?.linked, sets.first)
        XCTAssertFalse(try XCTUnwrap(reopened.videoSetContext(for: id)).hasReplacementChoice)
    }

    @MainActor
    func testSavedWorkoutAndItsLocalCardKeepHistoryUntilRelink() throws {
        let f = Fixture(), log = f.log
        let card = Post(date: .now, text: "腿日", workout: log)
        let file = try stateURL(AppData(logs: [log], posts: [card], clips: [f.original, f.replacement]))
        let store = FitnessStore(stateURL: file)
        store.removeClip(f.original)
        let restarted = FitnessStore(stateURL: file)
        XCTAssertEqual(restarted.data.logs.first, log)
        XCTAssertEqual(restarted.data.posts.first, card)
        let id = f.replacement.id
        let current = try XCTUnwrap(restarted.videoSetContext(for: id))
        XCTAssertTrue(current.canReplace(f.record))
        XCTAssertTrue(restarted.saveVideoSet(for: id, count: 9, replacing: f.record, kilograms: nil, expecting: current))
        let persisted = FitnessStore(stateURL: file)
        let updated = try XCTUnwrap(persisted.data.logs.first)
        XCTAssertEqual(updated.sets.count, 1)
        XCTAssertEqual(updated.sets.first?.id, f.record.id)
        XCTAssertEqual(updated.sets.first?.kilograms, f.record.kilograms)
        XCTAssertEqual(updated.sets.first?.videoClipID, id)
        XCTAssertEqual(updated.repetitions, 9)
        XCTAssertEqual(updated.weightedVolume, 382.5)
        XCTAssertEqual(persisted.data.posts.first?.workout, updated)
        XCTAssertEqual(persisted.data.posts.first?.text, card.text)
    }

    @MainActor
    func testLegacyDanglingSourceCanBeRelinkedButLiveAndPendingIDsAreReserved() throws {
        let f = Fixture()
        var log = f.log
        let remote = TrainingClip(station: f.original.station, workoutID: UUID())
        let pending = TrainingClip(station: f.original.station, workoutID: f.workoutID)
        let protected = [remote, pending].map {
            SetRecord(exercise: f.record.exercise, reps: 5, kilograms: nil, videoClipID: $0.id)
        }
        let wrong = SetRecord(exercise: ImportedExercise.bench.rawValue, reps: 4, kilograms: 20, videoClipID: UUID())
        let timed = SetRecord(exercise: f.record.exercise, reps: 10, kilograms: nil, timed: true, videoClipID: UUID())
        log.sets += protected + [wrong, timed]
        let file = try stateURL(AppData(logs: [log], clips: [f.replacement, remote], pendingPhoneClips: [pending]))
        let store = FitnessStore(stateURL: file)
        let id = f.replacement.id
        let current = try XCTUnwrap(store.videoSetContext(for: id))
        XCTAssertEqual(current.records.filter(current.canReplace), [f.record])
        for denied in protected + [wrong, timed] {
            XCTAssertFalse(store.saveVideoSet(for: id, count: 9, replacing: denied, kilograms: nil, expecting: current))
        }
        XCTAssertTrue(store.correctSet(f.record, in: log.id, amount: 7, kilograms: 50))
        XCTAssertFalse(store.saveVideoSet(for: id, count: 9, replacing: f.record, kilograms: nil, expecting: current))
        let fresh = try XCTUnwrap(store.videoSetContext(for: id))
        let corrected = try XCTUnwrap(fresh.records.first)
        XCTAssertTrue(store.saveVideoSet(for: id, count: 9, replacing: corrected, kilograms: nil, expecting: fresh))
        let sets = try XCTUnwrap(store.data.logs.first?.sets)
        XCTAssertEqual(sets.first?.kilograms, 50)
        XCTAssertEqual(sets.first?.videoClipID, id)
        XCTAssertEqual(Array(sets.dropFirst()), Array(log.sets.dropFirst()))
    }

    func testDuplicateIdentifiersAndAmbiguousOriginsCannotBeRelinked() throws {
        let f = Fixture()
        var duplicateID = f.record
        duplicateID.videoClipID = nil
        XCTAssertNil(FitnessStore.VideoSetContext(clip: f.replacement, sets: [f.record, duplicateID], libraryIDs: []))
        let duplicateSource = SetRecord(exercise: f.record.exercise, reps: 6, kilograms: nil, videoClipID: f.original.id)
        let ambiguous = try XCTUnwrap(FitnessStore.VideoSetContext(
            clip: f.replacement, sets: [f.record, duplicateSource], libraryIDs: [f.replacement.id]))
        XCTAssertFalse(ambiguous.canReplace(f.record))
        XCTAssertFalse(ambiguous.canReplace(duplicateSource))
        let noLibrary = try XCTUnwrap(FitnessStore.VideoSetContext(clip: f.replacement, sets: [f.record]))
        XCTAssertFalse(noLibrary.canReplace(f.record))
    }
}
