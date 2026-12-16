import XCTest
@testable import Fitness

final class MovementReminderTests: XCTestCase {
    private typealias Action = TrainingReview.Action

    private func temporaryState() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return root.appending(path: "state.json")
    }

    @MainActor
    func testLegacyStateKeepsReminderOutsideWorkoutsPostsPlanAndVideo() async throws {
        let url = try temporaryState()
        let clip = TrainingClip(station: GymStation.bench.rawValue, workoutID: UUID())
        let name = try XCTUnwrap(clip.recordedExerciseName)
        let record = SetRecord(exercise: name, reps: 8, kilograms: 40, videoClipID: clip.id)
        let log = WorkoutLog(id: try XCTUnwrap(clip.workoutID), date: .now, name: "上肢力量",
                             sets: [record], withinPlan: true)
        let post = Post(date: .now, text: "今天练了卧推", workout: log)
        let session = TrainingSession(name: "上肢力量", exercises: [Exercise(name: name)])
        let plan = Plan(fixed: [.monday: session])
        let legacy = AppData(didDismissOnboarding: true, plan: plan, logs: [log], posts: [post], clips: [clip])
        let original = try JSONEncoder().encode(legacy)
        XCTAssertFalse(String(decoding: original, as: UTF8.self).contains("movementReminders"))
        try original.write(to: url)

        let store = FitnessStore(stateURL: url)
        let action = Action(name, "次")
        XCTAssertNil(store.reminder(for: action))
        let privateText = "把三脚架往左移一点"
        XCTAssertTrue(store.saveReminder("  \(privateText)\n", for: action, replacing: nil))
        let reopened = FitnessStore(stateURL: url)
        XCTAssertEqual(reopened.reminder(for: action), privateText)
        XCTAssertEqual(reopened.data.logs, [log])
        XCTAssertEqual(reopened.data.posts, [post])
        XCTAssertEqual(reopened.clips, [clip])
        // Also prove that creating a new training card cannot copy a private note.
        XCTAssertTrue(reopened.addPost(text: "记一组", workout: reopened.data.logs.first))
        var publicData = reopened.data
        publicData.movementReminders = nil
        let payload = try JSONEncoder().encode(publicData)
        XCTAssertFalse(String(decoding: payload, as: UTF8.self).contains(privateText))
        XCTAssertEqual(reopened.plan, plan)
    }

    @MainActor
    func testExistingNameRulesShareOneReminderButUnitsAndVariantsStayIndependent() async throws {
        let url = try temporaryState()
        let store = FitnessStore(stateURL: url)
        let first = Action(" 俯卧 Ｙ 提拉 ", "次")
        let same = Action("俯卧y提拉", "次")
        let timed = Action("俯卧Y提拉", "秒")
        let variant = Action("俯卧T提拉", "次")
        XCTAssertTrue(store.saveReminder("从侧面拍", for: first, replacing: nil))
        XCTAssertEqual(store.reminder(for: same), "从侧面拍")
        XCTAssertTrue(store.saveReminder("换个角度", for: same, replacing: "从侧面拍"))
        XCTAssertEqual(store.data.movementReminders?.count, 1)
        XCTAssertNil(store.reminder(for: timed))
        XCTAssertNil(store.reminder(for: variant))
        XCTAssertTrue(store.saveReminder("带计时器", for: timed, replacing: nil))
        XCTAssertTrue(store.saveReminder("看看最后一次", for: variant, replacing: nil))
        XCTAssertTrue(store.saveReminder("高一点", for: Action("提踵", "次"), replacing: nil))

        let reopened = FitnessStore(stateURL: url)
        XCTAssertEqual(reopened.reminder(for: Action("站姿提踵", "次")), "高一点")
        XCTAssertEqual(reopened.reminder(for: first), "换个角度")
        XCTAssertTrue(reopened.saveReminder(nil, for: first, replacing: "换个角度"))
        let afterDeletion = FitnessStore(stateURL: url)
        XCTAssertNil(afterDeletion.reminder(for: same))
        XCTAssertEqual(afterDeletion.reminder(for: timed), "带计时器")
        XCTAssertNil(afterDeletion.reminder(for: Action("俯卧Y提拉", "分钟")))
        XCTAssertEqual(afterDeletion.reminder(for: variant), "看看最后一次")
        XCTAssertTrue(afterDeletion.resetLocalData())
        XCTAssertNil(FitnessStore(stateURL: url).data.movementReminders)
    }

    @MainActor
    func testStaleEditorCannotOverwriteDeleteOrReviveANewerReminder() async throws {
        let url = try temporaryState()
        let store = FitnessStore(stateURL: url)
        let action = Action("高位下拉", "次")
        XCTAssertTrue(store.saveReminder("原来", for: action, replacing: nil))
        XCTAssertFalse(store.saveReminder("另一张空白表单", for: action, replacing: nil))
        XCTAssertTrue(store.saveReminder("新的", for: action, replacing: "原来"))
        XCTAssertFalse(store.saveReminder("过期修改", for: action, replacing: "原来"))
        XCTAssertFalse(store.saveReminder(nil, for: action, replacing: "原来"))
        XCTAssertEqual(FitnessStore(stateURL: url).reminder(for: action), "新的")
        XCTAssertTrue(store.saveReminder(nil, for: action, replacing: "新的"))
        XCTAssertFalse(store.saveReminder("过期修改", for: action, replacing: "新的"))
        XCTAssertNil(FitnessStore(stateURL: url).data.movementReminders)
    }

    @MainActor
    func testValidationCountsTrimmedCharactersAndRejectsAnEmptyEdit() async throws {
        let url = try temporaryState()
        let store = FitnessStore(stateURL: url)
        let action = Action("平板支撑", "分钟")
        let limit = String(repeating: "🏋️", count: 120)
        XCTAssertFalse(store.saveReminder("提醒", for: Action(" \n\t", "次"), replacing: nil))
        XCTAssertFalse(store.saveReminder("提醒", for: Action("平板支撑", "组"), replacing: nil))
        XCTAssertTrue(store.saveReminder(" \n\(limit)\t", for: action, replacing: nil))
        XCTAssertFalse(store.saveReminder(" \n\t ", for: action, replacing: limit))
        XCTAssertFalse(store.saveReminder(limit + "字", for: action, replacing: limit))
        let reopened = FitnessStore(stateURL: url)
        XCTAssertEqual(reopened.reminder(for: action), limit)
        XCTAssertEqual(reopened.data.movementReminders?.count, 1)
    }

    @MainActor
    func testFailedWriteKeepsTheOriginalInMemoryAndAllowsRetry() async throws {
        let url = try temporaryState()
        let store = FitnessStore(stateURL: url)
        let action = Action("腿举", "次")
        XCTAssertTrue(store.saveReminder("旧", for: action, replacing: nil))
        let backup = url.deletingLastPathComponent().appending(path: "backup.json")
        let files = FileManager.default
        try files.moveItem(at: url, to: backup)
        try files.createDirectory(at: url, withIntermediateDirectories: false)
        XCTAssertFalse(store.saveReminder("新", for: action, replacing: "旧"))
        XCTAssertFalse(store.saveReminder(nil, for: action, replacing: "旧"))
        XCTAssertNotNil(store.storageError)
        XCTAssertEqual(store.reminder(for: action), "旧")
        try files.removeItem(at: url)
        try files.moveItem(at: backup, to: url)
        XCTAssertEqual(FitnessStore(stateURL: url).reminder(for: action), "旧")
        XCTAssertTrue(store.saveReminder("新", for: action, replacing: "旧"))
        XCTAssertNil(store.storageError)
        XCTAssertEqual(FitnessStore(stateURL: url).reminder(for: action), "新")
    }
}
