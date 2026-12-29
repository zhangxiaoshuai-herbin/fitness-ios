import XCTest
@testable import Fitness

final class CapturePlanTests: XCTestCase {
    func testLibraryOnlySuggestsTheSixSupportedRepetitionMovements() {
        let templates: [String: ImportedExercise] = [
            "徒手深蹲": .airSquat, "杠铃背蹲": .squat, "杠铃卧推": .bench, "高位下拉": .pulldown, "腿举": .legPress, "俯卧撑": .pushup
        ]
        let moves = LibraryMovement.all
        XCTAssertGreaterThanOrEqual(moves.count, 520)
        var matched = Set<String>()
        for move in moves {
            let plan = CapturePlan(name: move.name, unit: move.unit)
            let expected: ImportedExercise = move.unit == "次" ? templates[move.name] ?? .other : .other
            XCTAssertEqual(plan.suggestion, expected, move.name)
            XCTAssertEqual(plan.manualName(for: plan.suggestion), expected == .other ? move.name : nil, move.name)
            if plan.suggestion != .other { matched.insert(move.name) }
        }
        XCTAssertEqual(matched, Set(templates.keys))
    }

    func testAutomaticGuideNeverRenamesAnExerciseOrEnablesAnalysis() {
        let plan = CapturePlan(name: nil)
        XCTAssertTrue(plan.scansForEquipment(.other))
        XCTAssertNil(plan.suggestion.cameraStation)
        XCTAssertFalse(plan.scansForEquipment(.airSquat))
        XCTAssertFalse(CapturePlan(name: "哑铃卧推").scansForEquipment(.other))
        XCTAssertFalse(CapturePlan(name: "杠铃卧推").scansForEquipment(.other))
        XCTAssertFalse(CapturePlan(name: "俯卧撑", unit: "秒").scansForEquipment(.other))
    }

    func testMissingUnknownAndTimedNamesNeverDefaultToTheRack() {
        for name in [nil, "", "   \n\t"] as [String?] {
            let plan = CapturePlan(name: name)
            XCTAssertEqual(plan.suggestion, .other)
            XCTAssertNil(plan.manualName(for: .other))
        }
        for name in ["原地分腿蹲", "哑铃划船", "哑铃卧推", "自定义动作"] {
            let plan = CapturePlan(name: "  \(name)\n")
            XCTAssertEqual(plan.suggestion, .other)
            XCTAssertEqual(plan.manualName(for: .other), name)
            XCTAssertNil(plan.manualName(for: .squat))
        }
        for exercise in ImportedExercise.allCases where exercise != .other {
            let plan = CapturePlan(name: exercise.rawValue)
            XCTAssertEqual(plan.suggestion, exercise)
            XCTAssertEqual(plan.manualName(for: .other), exercise.rawValue)
            XCTAssertNil(plan.manualName(for: exercise))
            for unit in ["秒", "分钟"] {
                let timed = CapturePlan(name: exercise.rawValue, unit: unit)
                XCTAssertEqual(timed.suggestion, .other)
                XCTAssertEqual(timed.manualName(for: .other), exercise.rawValue)
                XCTAssertNil(timed.manualName(for: exercise))
            }
        }
    }

    func testDraftUsesSelectedMovementThenFallsBackToTheLastFreeSetWithItsUnit() {
        let session = TrainingSession(name: "全身训练", exercises: [
            Exercise(name: "杠铃背蹲"), Exercise(name: "徒手深蹲"),
            Exercise(name: "俯卧撑", timed: true, timeUnit: "秒")
        ])
        let previous = SetRecord(exercise: "杠铃卧推", reps: 6, kilograms: 40)
        var draft = WorkoutDraft(id: UUID(), startedAt: .now, session: session, withinPlan: true, sets: [previous])
        XCTAssertEqual(CapturePlan(draft: draft).suggestion, .squat)
        draft.exerciseIndex = 1
        XCTAssertEqual(CapturePlan(draft: draft).manualName(for: .other), "徒手深蹲")
        XCTAssertEqual(CapturePlan(draft: draft).suggestion, .airSquat)
        draft.exerciseIndex = 2
        XCTAssertEqual(CapturePlan(draft: draft).suggestion, .other)
        draft.session = TrainingSession(name: "自由训练")
        XCTAssertEqual(CapturePlan(draft: draft).suggestion, .bench)
        draft.sets.append(SetRecord(exercise: "高位下拉", reps: 30, kilograms: nil, timed: true, timeUnit: "秒"))
        XCTAssertEqual(CapturePlan(draft: draft).suggestion, .other)
        XCTAssertEqual(CapturePlan(draft: draft).manualName(for: .other), "高位下拉")
        XCTAssertEqual(CapturePlan(draft: nil).suggestion, .other)
    }

    func testConflictingStationPresetNeedsConfirmationBeforeChangingTheSelectedMovement() {
        let manual = CapturePlan(name: "徒手深蹲")
        XCTAssertTrue(manual.needsConfirmation(for: .squat, selected: .other))
        XCTAssertFalse(manual.needsConfirmation(for: nil, selected: .other))
        XCTAssertFalse(manual.needsConfirmation(for: .other, selected: .other))
        let planned = CapturePlan(name: "杠铃卧推")
        XCTAssertTrue(planned.needsConfirmation(for: .squat, selected: .bench))
        XCTAssertFalse(planned.needsConfirmation(for: .bench, selected: .bench))
        XCTAssertFalse(CapturePlan(name: nil).needsConfirmation(for: .bench, selected: .other))
    }

    func testManualLabelsDoNotChangeAnalysisEligibilityOrLegacyStationIdentity() throws {
        for exercise in ImportedExercise.allCases {
            // Older recordings have neither a source nor a manual movement field.
            let json = """
            {"id":"\(UUID().uuidString)","date":0,"station":"\(exercise.station)"}
            """
            var clip = try JSONDecoder().decode(TrainingClip.self, from: Data(json.utf8))
            XCTAssertNil(clip.manualMovement)
            XCTAssertEqual(clip.displayStation, exercise.station)
            XCTAssertEqual(clip.canAnalyze, exercise != .other)
            let name: String? = exercise == .other ? nil : exercise.rawValue
            XCTAssertEqual(clip.recordedExerciseName, name)
            clip.manualMovement = " \n"
            XCTAssertEqual(clip.displayStation, exercise.station)
            // Even a name normally associated with a template can label a timed recording.
            clip.manualMovement = exercise == .squat ? "杠铃卧推" : "杠铃背蹲"
            XCTAssertEqual(clip.displayStation, exercise == .other ? "杠铃背蹲" : exercise.station)
            XCTAssertEqual(clip.canAnalyze, exercise != .other)
            XCTAssertEqual(clip.recordedExerciseName, name)
            XCTAssertEqual(CaptureReceipt(clip).reviewing, exercise != .other)
            XCTAssertEqual(CaptureReceipt(clip, offerSelection: false, offerPlayback: true).reviewing,
                           exercise == .other)
        }
    }

    func testOnlyFreeFramingNeedsConfirmationAndEquipmentRequiresALiveMatch() {
        for level in [false, true] {
            for confirmed in [false, true] {
                for aligned in [false, true] {
                    XCTAssertEqual(PhoneFraming.ready(station: nil, level: level, outlineReady: aligned,
                                                      confirmed: confirmed), level && confirmed)
                    for station in GymStation.allCases {
                        XCTAssertEqual(PhoneFraming.ready(station: station, level: level, outlineReady: aligned,
                                                          confirmed: confirmed), level && (station == .airSquat ? confirmed : aligned),
                                       station.rawValue)
                    }
                }
            }
        }
    }

    @MainActor
    private func checkPlayback(_ clip: TrainingClip, name: String, workoutID: UUID, in store: FitnessStore) throws {
        XCTAssertEqual(clip.workoutID, workoutID)
        XCTAssertEqual(clip.station, ImportedExercise.other.station)
        XCTAssertEqual(clip.manualMovement, name)
        XCTAssertEqual(clip.displayStation, name)
        XCTAssertFalse(clip.canAnalyze)
        XCTAssertNil(clip.recordedExerciseName)
        XCTAssertFalse(clip.canOfferFirstAnalysis)
        let playback = CaptureReceipt(clip, offerPlayback: true)
        XCTAssertTrue(playback.reviewing)
        XCTAssertEqual(playback.recording(in: store.clips), clip)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.clipURL(clip).path))
        let item = try XCTUnwrap(store.videoReport(for: workoutID).items.first { $0.id == clip.id })
        XCTAssertEqual(item.phase, .playback)
        XCTAssertEqual(item.accounting, .unavailable)
        XCTAssertNil(item.suggestedCount)
        XCTAssertFalse(item.needsAction)
        XCTAssertNil(store.videoSetContext(for: clip.id))
        let selection = ClipAnalysisSelection(requestedTime: 0, frameTime: 0,
                                              torso: TorsoLocation(center: .zero, span: 0.2))
        XCTAssertFalse(store.enqueueAnalysis(for: clip.id, selection: selection))
        XCTAssertNil(store.analyzingClip)
    }

    @MainActor
    func testExplicitManualBodyweightSquatSurvivesFinishAndRelaunchAsPlaybackOnly() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let state = root.appending(path: "state.json")
        let store = FitnessStore(stateURL: state)
        let session = TrainingSession(name: "全身训练", exercises: [Exercise(name: "徒手深蹲")])
        let draft = try XCTUnwrap(store.openWorkout(session, withinPlan: false))
        let plan = CapturePlan(name: session.exercises[0].name)
        XCTAssertEqual(plan.suggestion, .airSquat)
        let file = try XCTUnwrap(store.reservePhoneClip(station: ImportedExercise.other.station, workoutID: draft.id,
                                                       manualMovement: plan.manualName(for: .other)))
        let clipID = try XCTUnwrap(store.pendingPhoneClips(for: draft.id).first?.id)
        let movie = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "squat-observed", withExtension: "mp4"))
        try files.copyItem(at: movie, to: file)
        let saved = await store.finishPhoneClip(at: file)
        let clip = try XCTUnwrap(saved)
        XCTAssertEqual(clip.id, clipID)
        try checkPlayback(clip, name: "徒手深蹲", workoutID: draft.id, in: store)
        let log = try XCTUnwrap(store.finishWorkout(draft.id))
        XCTAssertTrue(log.sets.isEmpty)
        XCTAssertEqual(log.capturedClips, 1)
        let reopened = FitnessStore(stateURL: state)
        let restored = try XCTUnwrap(reopened.clips.first)
        XCTAssertEqual(restored, clip)
        XCTAssertEqual(restored.source, .phone)
        try checkPlayback(restored, name: "徒手深蹲", workoutID: log.id, in: reopened)
        let report = reopened.videoReport(for: log.id)
        XCTAssertEqual(report.items.count, 1)
        XCTAssertEqual(report.count(.choose), 0)
        XCTAssertTrue(report.reviewQueue.isEmpty)
        XCTAssertTrue(try XCTUnwrap(reopened.data.logs.first).sets.isEmpty)
    }

    @MainActor
    func testExternalImportAndInterruptedSaveKeepTheirOriginalNamesAndWorkout() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let state = root.appending(path: "state.json")
        let store = FitnessStore(stateURL: state)
        let draft = try XCTUnwrap(store.openWorkout(TrainingSession(name: "上肢训练"), withinPlan: false))
        let fixture = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "camera-import", withExtension: "mp4"))
        let movie = try await ExternalRecording.silentMovie(from: fixture)
        defer { try? files.removeItem(at: movie) }
        let copy = root.appending(path: "another.mov")
        try files.copyItem(at: movie, to: copy)
        let generic = ImportedExercise.other.station
        let saved = await store.saveImportedClip(file: movie, station: generic, workoutID: nil, source: .gym,
                                                 manualMovement: "哑铃划船")
        let first = try XCTUnwrap(saved)
        XCTAssertTrue(store.attachClip(first.id, to: .existing(draft.id)))
        let timed = CapturePlan(name: "俯卧撑", unit: "秒")
        let staged = await store.stageImportedClip(file: copy, station: timed.suggestion.station,
                                                   workoutID: draft.id, source: .owned,
                                                   manualMovement: timed.manualName(for: timed.suggestion))
        let pending = try XCTUnwrap(staged)
        XCTAssertEqual(store.pendingPhoneClips(for: draft.id), [pending])
        let log = try XCTUnwrap(store.finishWorkout(draft.id))
        XCTAssertEqual(log.capturedClips, 1)
        let next = try XCTUnwrap(store.openWorkout(TrainingSession(name: "下一场"), withinPlan: false))

        let recovering = FitnessStore(stateURL: state)
        await recovering.recoverPendingPhoneClips()
        await recovering.recoverPendingPhoneClips()
        let reopened = FitnessStore(stateURL: state)
        XCTAssertTrue(reopened.pendingPhoneClips(for: nil).isEmpty)
        XCTAssertEqual(reopened.data.workoutDraft?.id, next.id)
        XCTAssertTrue(reopened.videoReport(for: next.id).items.isEmpty)
        let report = reopened.videoReport(for: draft.id)
        XCTAssertEqual(report.items.count, 2)
        XCTAssertEqual(report.count(.playback), 2)
        XCTAssertTrue(report.reviewQueue.isEmpty)
        let restored = try XCTUnwrap(reopened.data.logs.first { $0.id == draft.id })
        XCTAssertEqual(restored.capturedClips, 2)
        XCTAssertTrue(restored.sets.isEmpty)
        let gym = try XCTUnwrap(reopened.clips.first { $0.id == first.id })
        let owned = try XCTUnwrap(reopened.clips.first { $0.id == pending.id })
        XCTAssertEqual(gym.source, .gym)
        XCTAssertEqual(owned.source, .owned)
        try checkPlayback(gym, name: "哑铃划船", workoutID: draft.id, in: reopened)
        try checkPlayback(owned, name: "俯卧撑", workoutID: draft.id, in: reopened)
    }
}
