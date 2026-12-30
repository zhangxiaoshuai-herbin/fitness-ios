import UIKit
import XCTest

final class TrainingFlowTests: XCTestCase {
    @MainActor
    func testReportExplainsDifferentSetOutcomesAndPreviewsUnrecordedGoals() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FITNESS_UI_TEST_ID"] = UUID().uuidString
        app.launchEnvironment["FITNESS_UI_TEST_RECAP"] = "1"
        app.launch()
        let report = app.buttons["today.sessionReport"].firstMatch
        // The fixture may start on the previous day when run shortly after midnight.
        if !report.waitForExistence(timeout: 6) {
            let recent = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "最近一次训练")).firstMatch
            XCTAssertTrue(recent.waitForExistence(timeout: 18))
            if !recent.isHittable { app.swipeUp() }
            waitForVisibleAction(recent)
            recent.tap()
        } else {
            waitForVisibleAction(report)
            report.tap()
        }
        XCTAssertTrue(app.navigationBars["训练报告"].waitForExistence(timeout: 15))
        let count = app.staticTexts["report.planCount"]
        XCTAssertTrue(count.waitForExistence(timeout: 10))
        XCTAssertTrue(count.label.contains("4 / 6"), count.label)
        XCTAssertTrue(app.staticTexts["report.duration"].label.contains("42 分"))
        for label in ["达到目标 2 组", "未达目标 1 组", "缺重量 1 组", "未记 2 组"] {
            XCTAssertTrue(app.staticTexts[label].exists, label)
        }
        let rest = app.buttons["report.remaining"]
        waitForVisibleAction(rest)
        attachPreview("练后报告", in: app)
        let comparison = app.staticTexts["report.comparison"].firstMatch
        if !comparison.isHittable { app.swipeUp() }
        XCTAssertTrue(comparison.waitForExistence(timeout: 10))
        XCTAssertTrue(comparison.label.contains("比上次多 2 次"), comparison.label)
        if !rest.isHittable { app.swipeDown() }
        waitForVisibleAction(rest)
        rest.tap()
        let start = app.buttons["remaining.start"]
        waitForVisibleAction(start)
        XCTAssertTrue(app.staticTexts["remaining.goal.0"].label.contains("1 组 × 8 次 · 40 kg"))
        XCTAssertTrue(app.staticTexts["remaining.goal.1"].label.contains("1 组 × 10 次 · 35 kg"))
        XCTAssertFalse(app.staticTexts["remaining.goal.2"].exists)
        attachPreview("未记组预览", in: app)
        app.navigationBars.buttons["关闭"].tap()
        waitForVisibleAction(rest)
        rest.tap()
        waitForVisibleAction(start)
        start.tap()
        XCTAssertTrue(app.navigationBars["训练中"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["上肢力量 · 未记组"].waitForExistence(timeout: 10))
        let finish = app.navigationBars.buttons["workout.finish"]
        XCTAssertTrue(finish.waitForExistence(timeout: 10))
        XCTAssertFalse(finish.isEnabled)
        app.terminate()
        app.launch()
        let resume = app.buttons["workout.resume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["today.progress"].label.contains("已记 0 组"))
    }

    @MainActor
    func testLocalClipStartsFreeWorkoutSurvivesRelaunchAndAppearsInReport() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FITNESS_UI_TEST_ID"] = UUID().uuidString
        app.launchEnvironment["FITNESS_UI_TEST_UNASSIGNED_CLIP"] = "1"
        app.launch()
        let camera = app.buttons["today.camera"]
        XCTAssertTrue(camera.waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["workout.resume"].exists)
        XCTAssertFalse(app.buttons["today.sessionReport"].exists)
        camera.tap()
        let library = app.buttons["本机录像"]
        XCTAssertTrue(library.waitForExistence(timeout: 12))
        if !library.isHittable { app.swipeUp() }
        waitForVisibleAction(library)
        library.tap()
        let more = app.buttons["clip.library.more"].firstMatch
        waitForVisibleAction(more)
        more.tap()
        let export = app.buttons["clip.library.export"].firstMatch
        let copy = export.waitForExistence(timeout: 3) ? export : app.buttons["另存到「文件」"].firstMatch
        waitForVisibleAction(copy)
        copy.tap()
        XCTAssertTrue(app.staticTexts["clip.export.notice"].waitForExistence(timeout: 10))
        let cancelCopy = app.buttons["clip.export.cancel"]
        waitForVisibleAction(cancelCopy)
        cancelCopy.tap()
        let attach = app.buttons["clip.attach"]
        waitForVisibleAction(attach)
        attach.tap()
        let start = app.buttons["开始自由训练"]
        waitForVisibleAction(start)
        start.tap()
        XCTAssertTrue(app.staticTexts["clip.attached"].waitForExistence(timeout: 12))
        XCTAssertTrue(attach.waitForNonExistence(timeout: 10))
        let back = app.navigationBars["本机录像"].buttons.firstMatch
        waitForVisibleAction(back)
        attachPreview("录像归入训练", in: app)
        back.tap()
        let close = app.navigationBars.buttons["关闭"]
        waitForVisibleAction(close)
        close.tap()
        let resume = app.buttons["workout.resume"]
        waitForVisibleAction(resume)
        app.terminate()
        app.launch()
        XCTAssertTrue(resume.waitForExistence(timeout: 20))
        let progress = app.staticTexts["today.progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: 10))
        XCTAssertTrue(progress.label.contains("1 段录像"), progress.label)
        resume.tap()
        let finish = app.navigationBars.buttons["workout.finish"]
        waitForVisibleAction(finish)
        finish.tap()
        XCTAssertTrue(app.navigationBars["训练报告"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["report.clip.1"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["report.clip.2"].exists)
    }

    @MainActor
    func testDiaryOpensAnExampleThenRoutesToTodaysMeal() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FITNESS_UI_TEST_ID"] = UUID().uuidString
        app.launch()
        skipWelcome(in: app)
        let note = app.buttons["today.note-gym"]
        XCTAssertTrue(note.waitForExistence(timeout: 12))
        if !note.isHittable { app.swipeUp() }
        waitForVisibleAction(note)
        note.tap()
        let detail = app.navigationBars["示例手记"]
        XCTAssertTrue(detail.waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["鞋尖终于没出画"].exists)
        attachPreview("示例手记详情", in: app)
        detail.buttons.firstMatch.tap()
        // Verify the pop before waiting on the restored home timeline.
        // A single accessibility snapshot on a busy simulator can take 15 s.
        XCTAssertTrue(detail.waitForNonExistence(timeout: 40), "仍停留在示例手记")
        let meal = app.buttons["today.meal"].firstMatch
        XCTAssertTrue(meal.waitForExistence(timeout: 30), "返回今天后未找到用餐入口")
        waitForVisibleAction(meal, timeout: 45)
        meal.tap()
        XCTAssertTrue(app.navigationBars["今天吃什么"].waitForExistence(timeout: 25))
    }

    @MainActor
    func testFirstHomeOpensTheWeeklyPlannerAfterSkippingOnboarding() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FITNESS_UI_TEST_ID"] = UUID().uuidString
        app.launch()
        skipWelcome(in: app, capture: true)
        let plan = app.buttons["today.planFirst"]
        waitForVisibleAction(plan)
        XCTAssertFalse(app.buttons["workout.resume"].exists)
        XCTAssertFalse(app.buttons["today.sessionReport"].exists)
        attachPreview("首页 · 还没有计划", in: app)
        plan.tap()
        XCTAssertTrue(app.navigationBars["生成训练计划"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["training.preview"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testPostponingTodaysSessionPersistsAndAllowsAFreeWorkout() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FITNESS_UI_TEST_ID"] = UUID().uuidString
        app.launchEnvironment["FITNESS_UI_TEST_PLANNED_TODAY"] = "1"
        app.launch()
        let postpone = app.buttons["today.postpone"]
        XCTAssertTrue(postpone.waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["全身力量"].firstMatch.waitForExistence(timeout: 10))
        attachPreview("首页 · 计划日", in: app)
        app.buttons["today.planDetails"].tap()
        XCTAssertTrue(app.staticTexts["单臂哑铃划船"].waitForExistence(timeout: 10))
        app.navigationBars.buttons["完成"].tap()
        waitForVisibleAction(postpone)
        if !postpone.isHittable { app.swipeUp() }
        postpone.tap()
        let confirmation = app.alerts.buttons["好"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 10))
        confirmation.tap()
        let rest = app.staticTexts["today.restTitle"]
        XCTAssertTrue(rest.waitForExistence(timeout: 10))
        XCTAssertTrue(confirmation.waitForNonExistence(timeout: 10))
        app.terminate()
        app.launch()
        XCTAssertTrue(rest.waitForExistence(timeout: 20))
        XCTAssertFalse(postpone.exists)
        XCTAssertFalse(app.buttons["today.planFirst"].exists)
        let free = app.buttons["today.freeWorkout"]
        waitForVisibleAction(free)
        attachPreview("首页 · 休息日", in: app)
        free.tap()
        XCTAssertTrue(app.navigationBars["训练中"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.textFields["动作名称"].waitForExistence(timeout: 10))
        let finish = app.navigationBars.buttons["workout.finish"]
        XCTAssertTrue(finish.waitForExistence(timeout: 10))
        XCTAssertFalse(finish.isEnabled)
    }

    @MainActor
    func testSaveReminderFromReplayAndSeeItBeforeLoggingTheNextSet() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FITNESS_UI_TEST_ID"] = UUID().uuidString
        app.launchEnvironment["FITNESS_UI_TEST_WINDOW"] = "1"
        app.launchEnvironment["FITNESS_UI_TEST_TEMPO"] = "1"
        app.launchEnvironment["FITNESS_UI_TEST_REMINDER"] = "1"
        app.launch()
        let report = app.buttons["today.sessionReport"]
        XCTAssertTrue(report.waitForExistence(timeout: 20))
        if !report.isHittable { app.swipeUp() }
        waitForVisibleAction(report)
        report.tap()
        let compare = app.buttons["tempo.compare"]
        XCTAssertTrue(compare.waitForExistence(timeout: 15))
        if !compare.isHittable { app.swipeUp() }
        waitForVisibleAction(compare)
        compare.tap()
        XCTAssertTrue(app.buttons["compare.rep.1"].waitForExistence(timeout: 20))
        let edit = app.navigationBars.buttons["reminder.open"]
        waitForVisibleAction(edit)
        edit.tap()
        let idea = app.buttons["reminder.idea"], save = app.buttons["reminder.save"]
        waitForVisibleAction(idea)
        XCTAssertFalse(save.isEnabled)
        idea.tap()
        waitForVisibleAction(save)
        save.tap()
        XCTAssertTrue(idea.waitForNonExistence(timeout: 10))
        let back = app.navigationBars["逐次节奏"].buttons.firstMatch
        waitForVisibleAction(back)
        back.tap()
        let next = app.buttons["report.repeatWorkout"]
        XCTAssertTrue(next.waitForExistence(timeout: 15))
        for _ in 0..<4 where !next.isHittable { app.swipeUp() }
        waitForVisibleAction(next)
        next.tap()
        let note = app.buttons["reminder.workout"]
        XCTAssertTrue(note.waitForExistence(timeout: 15))
        XCTAssertTrue(note.label.contains("最后一遍脚的位置"))
        XCTAssertFalse(app.navigationBars.buttons["workout.finish"].isEnabled)
        app.terminate()
        app.launch()
        let resume = app.buttons["workout.resume"]
        waitForVisibleAction(resume)
        resume.tap()
        waitForVisibleAction(note)
        XCTAssertTrue(note.label.contains("最后一遍脚的位置"))
        attachPreview("下一次练前提醒", in: app)
        note.tap()
        let remove = app.buttons["reminder.remove"]
        waitForVisibleAction(remove)
        remove.tap()
        let confirm = app.buttons["确认移除"]
        waitForVisibleAction(confirm)
        confirm.tap()
        XCTAssertTrue(note.waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.navigationBars["训练中"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.navigationBars.buttons["workout.finish"].isEnabled)
    }

    @MainActor
    func testCompareTwoRepsScrubBothAndReturnToOneLoop() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FITNESS_UI_TEST_ID"] = UUID().uuidString
        app.launchEnvironment["FITNESS_UI_TEST_WINDOW"] = "1"
        app.launchEnvironment["FITNESS_UI_TEST_TEMPO"] = "1"
        app.launch()
        let report = app.buttons["today.sessionReport"]
        XCTAssertTrue(report.waitForExistence(timeout: 20))
        if !report.isHittable { app.swipeUp() }
        report.tap()
        let compare = app.buttons["tempo.compare"]
        XCTAssertTrue(compare.waitForExistence(timeout: 12))
        if !compare.isHittable { app.swipeUp() }
        waitForVisibleAction(compare)
        attachPreview("报告直接回看", in: app)
        compare.tap()
        let first = app.buttons["compare.rep.1"], last = app.buttons["compare.rep.3"]
        XCTAssertTrue(first.waitForExistence(timeout: 15))
        XCTAssertTrue(last.waitForExistence(timeout: 10))
        let summary = app.staticTexts["compare.summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 10))
        XCTAssertTrue(summary.label.contains("分别用时约"), summary.label)
        let beforeFirst = first.label, beforeLast = last.label
        let slider = app.sliders["compare.progress"]
        XCTAssertTrue(slider.waitForExistence(timeout: 10))
        if !slider.isHittable { app.swipeUp() }
        slider.adjust(toNormalizedSliderPosition: 0.25)
        func waitForLabel(_ view: XCUIElement, _ format: String, _ text: String) {
            let predicate = NSPredicate(format: format, text)
            let ready = XCTNSPredicateExpectation(predicate: predicate, object: view)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 15), .completed)
        }
        waitForLabel(first, "exists == true AND label != %@", beforeFirst)
        waitForLabel(last, "exists == true AND label != %@", beforeLast)
        attachPreview("两次动作对照", in: app)
        let bend = app.buttons["compare.bend"]
        if !bend.isHittable { app.swipeDown() }
        bend.tap()
        waitForLabel(first, "exists == true AND label CONTAINS %@", "61°")
        waitForLabel(last, "exists == true AND label CONTAINS %@", "59°")
        XCTAssertFalse(slider.exists)
        attachPreview("两次弯曲定格", in: app)
        last.tap()
        waitForLabel(app.staticTexts["tempo.current"], "exists == true AND label CONTAINS %@", "第 3 次")
        XCTAssertFalse(first.exists)
    }

    @MainActor
    func testFocusFindsFirstAndLatestMomentsAndSavesTheCorrection() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FITNESS_UI_TEST_ID"] = UUID().uuidString
        app.launchEnvironment["FITNESS_UI_TEST_WINDOW"] = "1"
        app.launchEnvironment["FITNESS_UI_TEST_TEMPO"] = "1"
        app.launchEnvironment["FITNESS_UI_TEST_FOCUS"] = "1"
        app.launch()
        let report = app.buttons["today.sessionReport"]
        XCTAssertTrue(report.waitForExistence(timeout: 20))
        if !report.isHittable { app.swipeUp() }
        report.tap()
        let early = app.buttons["focus.jump.1"], late = app.buttons["focus.jump.3"]
        waitForVisibleAction(early)
        XCTAssertTrue(app.staticTexts["focus.frequency"].label.contains("2 段"))
        XCTAssertTrue(app.staticTexts["focus.finding"].label.contains("臀部先抬"))
        XCTAssertTrue(early.label.contains("第 1 次"))
        XCTAssertTrue(late.label.contains("第 2 次"))
        XCTAssertFalse(app.buttons["report.clip.1"].exists)
        XCTAssertFalse(app.buttons["coach.jump.3"].exists)
        attachPreview("多段录像的动作重点", in: app)
        early.tap()
        let position = app.staticTexts["coach.position"]
        XCTAssertTrue(position.waitForExistence(timeout: 15))
        XCTAssertTrue(position.label.replacingOccurrences(of: ",", with: ".").contains("2.50"))
        let back = app.navigationBars["回看训练"].buttons.firstMatch
        waitForVisibleAction(back)
        back.tap()
        waitForVisibleAction(late)
        late.tap()
        XCTAssertTrue(position.waitForExistence(timeout: 15))
        XCTAssertTrue(position.label.replacingOccurrences(of: ",", with: ".").contains("5.50"))
        let edit = app.navigationBars.buttons["reminder.open"]
        waitForVisibleAction(edit)
        edit.tap()
        let idea = app.buttons["reminder.idea"]
        waitForVisibleAction(idea)
        XCTAssertTrue(idea.label.contains("让肩上的杠和臀部一起升起"))
        idea.tap()
        let save = app.buttons["reminder.save"]
        waitForVisibleAction(save)
        attachPreview("回放存为下次提醒", in: app)
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 12))
        waitForVisibleAction(edit)
        edit.tap()
        let text = app.descendants(matching: .any)["reminder.text"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 12))
        XCTAssertTrue((text.value as? String)?.contains("让肩上的杠和臀部一起升起") == true)
        XCTAssertFalse(idea.exists)
    }

    @MainActor
    func testTapCoachingOpensTheObservedMoment() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FITNESS_UI_TEST_ID"] = UUID().uuidString
        app.launchEnvironment["FITNESS_UI_TEST_WINDOW"] = "1"
        app.launchEnvironment["FITNESS_UI_TEST_TEMPO"] = "1"
        app.launchEnvironment["FITNESS_UI_TEST_CUE"] = "1"
        app.launch()
        let report = app.buttons["today.sessionReport"]
        XCTAssertTrue(report.waitForExistence(timeout: 20))
        if !report.isHittable { app.swipeUp() }
        report.tap()
        let jump = app.buttons["coach.jump.1"]
        XCTAssertTrue(jump.waitForExistence(timeout: 15))
        if !jump.isHittable { app.swipeUp() }
        waitForVisibleAction(jump)
        XCTAssertTrue(jump.label.contains("第 2 次"))
        let reportImage = XCTAttachment(screenshot: app.screenshot())
        reportImage.name = "Coach in the workout report"
        reportImage.lifetime = .keepAlways
        add(reportImage)
        jump.tap()
        let position = app.staticTexts["coach.position"]
        XCTAssertTrue(position.waitForExistence(timeout: 15))
        XCTAssertTrue(position.label.contains("第 2 次"))
        XCTAssertTrue(position.label.replacingOccurrences(of: ",", with: ".").contains("5.50"))
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Second repetition at 5.50 seconds"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    @MainActor
    private func stalledReplay() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FITNESS_UI_TEST_ID"] = UUID().uuidString
        app.launchEnvironment["FITNESS_UI_TEST_WINDOW"] = "1"
        app.launchEnvironment["FITNESS_UI_TEST_TEMPO"] = "1"
        app.launchEnvironment["FITNESS_UI_TEST_REPLAY_STALL"] = "1"
        app.launch()
        let report = app.buttons["today.sessionReport"]
        XCTAssertTrue(report.waitForExistence(timeout: 20))
        if !report.isHittable { app.swipeUp() }
        waitForVisibleAction(report)
        report.tap()
        let link = app.buttons["tempo.open"]
        XCTAssertTrue(link.waitForExistence(timeout: 15))
        if !link.isHittable { app.swipeUp() }
        waitForVisibleAction(link)
        link.tap()
        let retry = app.buttons["tempo.retry"]
        waitForVisibleAction(retry)
        XCTAssertTrue(app.buttons["tempo.original"].exists)
        XCTAssertFalse(app.buttons["tempo.play"].exists)
        return app
    }

    @MainActor
    func testStalledReplayCanRetryTheSelectedRepetition() {
        let app = stalledReplay()
        let current = app.staticTexts["tempo.current"]
        let before = current.label
        XCTAssertTrue(before.contains("第 1 次"))
        attachPreview("慢放超时恢复入口", in: app)
        app.buttons["tempo.retry"].tap()
        waitForVisibleAction(app.buttons["tempo.play"])
        XCTAssertEqual(current.label, before)
        XCTAssertFalse(app.buttons["tempo.retry"].exists)
        attachPreview("重试后恢复第一遍", in: app)
    }

    @MainActor
    func testStalledReplayOpensOriginalWithoutAnotherAttempt() {
        let app = stalledReplay()
        app.buttons["tempo.original"].tap()
        XCTAssertTrue(app.navigationBars["回看训练"].waitForExistence(timeout: 20))
        attachPreview("慢放超时后打开原片", in: app)
    }

    @MainActor
    func testReportOpensLoopForEachRepetitionAndChangesSpeed() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FITNESS_UI_TEST_ID"] = UUID().uuidString
        app.launchEnvironment["FITNESS_UI_TEST_WINDOW"] = "1"
        app.launchEnvironment["FITNESS_UI_TEST_TEMPO"] = "1"
        app.launch()
        let report = app.buttons["today.sessionReport"]
        XCTAssertTrue(report.waitForExistence(timeout: 20))
        if !report.isHittable { app.swipeUp() }
        report.tap()
        let selfCheck = app.buttons["coach.jump.1"]
        XCTAssertTrue(selfCheck.waitForExistence(timeout: 15))
        XCTAssertTrue(selfCheck.label.contains("第 3 次"))
        let link = app.buttons["tempo.open"]
        XCTAssertTrue(link.waitForExistence(timeout: 12))
        if !link.isHittable { app.swipeUp() }
        waitForVisibleAction(link)
        link.tap()
        XCTAssertTrue(app.navigationBars["逐次节奏"].waitForExistence(timeout: 12))
        let summary = app.staticTexts["tempo.summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 10))
        XCTAssertTrue(summary.label.contains("平均每隔约 3 秒回位一次，含中间休息"), summary.label)
        let control = app.buttons["tempo.play"]
        let current = app.staticTexts["tempo.current"]
        func waitForPlayer() {
            let predicate = NSPredicate(format: "exists == true AND enabled == true")
            let ready = XCTNSPredicateExpectation(predicate: predicate, object: control)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 20), .completed)
        }
        waitForPlayer()
        XCTAssertTrue(current.label.contains("第 1 次"))
        let split = app.staticTexts["tempo.split"]
        XCTAssertTrue(split.waitForExistence(timeout: 12))
        XCTAssertTrue(split.label.contains("到定格 1.1 秒"), split.label)
        let parts = app.segmentedControls["tempo.part"]
        let approach = parts.buttons["到定格"]
        if !approach.isHittable { app.swipeUp() }
        waitForVisibleAction(approach)
        approach.tap()
        waitForPlayer()
        XCTAssertTrue(current.label.contains("到定格 1.1 秒"), current.label)
        let returning = parts.buttons["定格到回位"]
        returning.tap()
        waitForPlayer()
        XCTAssertTrue(current.label.contains("定格到回位 1.0 秒"), current.label)
        attachPreview("分段慢放", in: app)
        let second = app.buttons["tempo.rep.2"]
        let trainingTab = app.tabBars.buttons["训练"]
        XCTAssertFalse(trainingTab.exists && trainingTab.isHittable)
        if !second.isHittable { app.swipeUp() }
        waitForVisibleAction(second)
        second.tap()
        // The old loop may still be enabled until SwiftUI applies the new selection.
        let switched = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND label CONTAINS %@", "第 2 次"), object: current
        )
        XCTAssertEqual(XCTWaiter.wait(for: [switched], timeout: 10), .completed, current.label)
        waitForPlayer()
        XCTAssertTrue(current.label.contains("第 2 次"), current.label)
        XCTAssertTrue(current.label.contains("定格到回位 1.1 秒"), current.label)
        parts.buttons["整次"].tap()
        waitForPlayer()
        XCTAssertFalse(current.label.contains("定格"))
        let normal = app.segmentedControls.buttons["原速"]
        normal.tap()
        XCTAssertTrue(normal.isSelected)
        let prior = control.label
        control.tap()
        XCTAssertNotEqual(control.label, prior)
        attachPreview("逐次节奏与循环慢放", in: app)
        app.navigationBars["逐次节奏"].buttons.firstMatch.tap()
        XCTAssertTrue(link.waitForExistence(timeout: 10))
        waitForVisibleAction(trainingTab)
    }

    @MainActor
    func testSearchByPositionRequiresAnotherTapAndUndoRestoresTheOriginalStart() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FITNESS_UI_TEST_ID"] = UUID().uuidString
        app.launchEnvironment["FITNESS_UI_TEST_LOCATE"] = "1"
        app.launch()
        func reveal(_ control: XCUIElement) {
            XCTAssertTrue(control.waitForExistence(timeout: 25))
            if !control.isHittable {
                if control.frame.midY < app.frame.midY { app.swipeDown() } else { app.swipeUp() }
            }
            waitForVisibleAction(control)
        }
        let report = app.buttons["today.sessionReport"]
        reveal(report)
        report.tap()
        let row = app.buttons["report.clip.1"]
        reveal(row)
        row.tap()
        let range = app.staticTexts["clip.range"]
        let bystander = app.buttons["pose.person.1"]
        let lifter = app.buttons["pose.person.2"]
        let start = app.buttons["clip.analyzeSelected"]
        let locate = app.buttons["clip.locate"]
        reveal(locate)
        XCTAssertTrue(bystander.exists)
        XCTAssertFalse(lifter.exists)
        let original = range.label
        XCTAssertTrue(original.hasPrefix("0:00.00"))
        // One accidental tap on the only detected person must be reversible
        // without starting a job or moving the chosen range.
        reveal(bystander)
        bystander.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 12))
        bystander.tap()
        XCTAssertTrue(start.waitForNonExistence(timeout: 12))
        reveal(locate)
        XCTAssertEqual(range.label, original)
        locate.tap()
        let image = app.descendants(matching: .any)["clip.markImage"].firstMatch
        let find = app.buttons["clip.findArea"]
        XCTAssertTrue(image.waitForExistence(timeout: 12))
        XCTAssertTrue(find.exists)
        XCTAssertFalse(find.isEnabled)
        XCTAssertFalse(bystander.exists)
        // First mark empty background. A perfectly usable person on the
        // other side must not make this search appear successful.
        image.coordinate(withNormalizedOffset: CGVector(dx: 0.91, dy: 0.20)).tap()
        reveal(find)
        find.tap()
        XCTAssertTrue(app.staticTexts["clip.previewWarning"].waitForExistence(timeout: 25))
        XCTAssertEqual(range.label, original)
        XCTAssertFalse(start.exists)
        image.coordinate(withNormalizedOffset: CGVector(dx: 0.54, dy: 0.59)).tap()
        reveal(find)
        attachPreview("按位置找人", in: app)
        find.tap()
        reveal(lifter)
        XCTAssertTrue(range.label.hasPrefix("0:00.25"))
        XCTAssertTrue(bystander.exists)
        XCTAssertFalse(start.exists)
        XCTAssertEqual(lifter.value as? String, "未选中")
        lifter.tap()
        reveal(start)
        XCTAssertEqual(lifter.value as? String, "已选中")
        XCTAssertEqual(bystander.value as? String, "未选中")
        attachPreview("换帧后确认本人", in: app)
        let undo = app.buttons["clip.undoSearch"]
        reveal(undo)
        undo.tap()
        XCTAssertTrue(lifter.waitForNonExistence(timeout: 15))
        reveal(locate)
        XCTAssertEqual(range.label, original)
        XCTAssertFalse(start.exists)
        XCTAssertFalse(undo.exists)
        locate.tap()
        let cancel = app.buttons["clip.cancelArea"]
        reveal(cancel)
        cancel.tap()
        XCTAssertTrue(bystander.waitForExistence(timeout: 12))
        XCTAssertFalse(start.exists)
        XCTAssertEqual(range.label, original)
    }

    @MainActor
    func testLegPressRequiresSideConfirmationAndCanStillBeCheckedManually() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FITNESS_UI_TEST_ID"] = UUID().uuidString
        app.launchEnvironment["FITNESS_UI_TEST_LEG_PRESS"] = "1"
        app.launch()
        let report = app.buttons["today.sessionReport"]
        XCTAssertTrue(report.waitForExistence(timeout: 20))
        if !report.isHittable { app.swipeUp() }
        report.tap()
        let clip = app.buttons["report.clip.1"]
        XCTAssertTrue(clip.waitForExistence(timeout: 12))
        if !clip.isHittable { app.swipeUp() }
        clip.tap()
        let side = app.buttons["clip.tryLegPress"]
        let range = app.staticTexts["clip.range"]
        XCTAssertTrue(side.waitForExistence(timeout: 12))
        XCTAssertFalse(range.exists)
        if !side.isHittable { app.swipeUp() }
        side.tap()
        let confirm = app.buttons["legPress.confirmSide"]
        waitForVisibleAction(confirm)
        XCTAssertTrue(app.buttons["legPress.play"].exists)
        XCTAssertFalse(range.exists)
        XCTAssertFalse(app.buttons["clip.analyzeSelected"].exists)
        attachPreview("腿举侧拍确认", in: app)
        confirm.tap()
        XCTAssertTrue(range.waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["clip.analyzeSelected"].exists)
        app.buttons["clip.cancelSelection"].tap()
        let manual = app.buttons["手动核对本段次数"]
        waitForVisibleAction(manual)
        manual.tap()
        XCTAssertTrue(app.buttons["取消"].waitForExistence(timeout: 10))
        app.buttons["取消"].tap()
        XCTAssertTrue(side.waitForExistence(timeout: 10))
    }

    @MainActor
    func testEndPreviewCanCancelConfirmAndRestoreOriginalRange() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FITNESS_UI_TEST_ID"] = UUID().uuidString
        app.launchEnvironment["FITNESS_UI_TEST_WINDOW"] = "1"
        app.launch()
        let report = app.buttons["today.sessionReport"]
        XCTAssertTrue(report.waitForExistence(timeout: 20))
        if !report.isHittable { app.swipeUp() }
        report.tap()
        let clip = app.buttons["report.clip.1"]
        XCTAssertTrue(clip.waitForExistence(timeout: 12))
        if !clip.isHittable { app.swipeUp() }
        clip.tap()
        let edit = app.buttons["clip.editEnd"]
        let range = app.staticTexts["clip.range"]
        XCTAssertTrue(edit.waitForExistence(timeout: 15))
        let fullRange = range.label
        XCTAssertFalse(fullRange.isEmpty)
        func openPicker() {
            if !edit.isHittable { app.swipeUp() }
            edit.tap()
            XCTAssertTrue(app.navigationBars["调整终点"].waitForExistence(timeout: 8))
        }
        openPicker()
        app.buttons["终点提前一格"].tap()
        app.buttons["取消"].tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 8))
        XCTAssertEqual(range.label, fullRange)
        openPicker()
        app.sliders["分析终点"].adjust(toNormalizedSliderPosition: 0.45)
        XCTAssertTrue(app.descendants(matching: .any)["clip.endPreview"].waitForExistence(timeout: 10))
        attachPreview("选段与片尾预览", in: app)
        app.buttons["确定"].tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 8))
        XCTAssertNotEqual(range.label, fullRange)
        openPicker()
        app.buttons["恢复到片尾"].tap()
        app.buttons["确定"].tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 8))
        XCTAssertEqual(range.label, fullRange)
    }

    @MainActor
    func testReselectionCannotCrossTheStopAndCancelKeepsTheReview() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FITNESS_UI_TEST_ID"] = UUID().uuidString
        app.launchEnvironment["FITNESS_UI_TEST_WINDOW"] = "1"
        app.launchEnvironment["FITNESS_UI_TEST_STOP"] = "1"
        app.launch()
        let report = app.buttons["today.sessionReport"]
        XCTAssertTrue(report.waitForExistence(timeout: 20))
        if !report.isHittable { app.swipeUp() }
        report.tap()
        let clip = app.buttons["report.clip.1"]
        XCTAssertTrue(clip.waitForExistence(timeout: 12))
        if !clip.isHittable { app.swipeUp() }
        clip.tap()
        let resume = app.buttons["clip.resumeTracking"]
        waitForVisibleAction(resume)
        let headline = app.staticTexts["中断前确认 1 次完整往返"]
        XCTAssertTrue(headline.exists)
        attachPreview("中断后重新选人", in: app)
        resume.tap()
        let range = app.staticTexts["clip.range"]
        XCTAssertTrue(range.waitForExistence(timeout: 20))
        XCTAssertTrue(range.label.contains("0:04.00"), range.label)
        XCTAssertTrue(range.label.contains("0:09.75"), range.label)
        XCTAssertFalse(app.buttons["clip.editEnd"].exists)
        let earlier = app.buttons["clip.earlier"]
        XCTAssertFalse(earlier.isEnabled)
        let later = app.buttons["clip.later"]
        waitForVisibleAction(later)
        later.tap()
        waitForVisibleAction(earlier)
        XCTAssertTrue(range.label.contains("0:04.25"), range.label)
        earlier.tap()
        XCTAssertFalse(earlier.isEnabled)
        app.buttons["clip.cancelSelection"].tap()
        waitForVisibleAction(resume)
        XCTAssertTrue(headline.exists)
        XCTAssertFalse(app.buttons["videoSet.open"].exists)
    }

    @MainActor
    func testWorkoutReportCanVerifyHiddenClipAndKeepSelectionAfterFiltering() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FITNESS_UI_TEST_ID"] = UUID().uuidString
        app.launchEnvironment["FITNESS_UI_TEST_REPORT"] = "1"
        app.launch()
        func openReport() {
            let report = app.buttons["today.sessionReport"]
            XCTAssertTrue(report.waitForExistence(timeout: 20))
            if !report.isHittable { app.swipeUp() }
            report.tap()
            XCTAssertTrue(app.navigationBars["训练报告"].waitForExistence(timeout: 12))
        }
        openReport()
        let summary = app.staticTexts["report.videoSummary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 10))
        XCTAssertTrue(summary.label.contains("1 段待核对"))
        XCTAssertFalse(app.buttons["report.clip.1"].exists)
        let filter = app.switches["report.needsAction"].firstMatch
        XCTAssertTrue(filter.waitForExistence(timeout: 8))
        filter.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        let first = app.buttons["report.clip.1"]
        XCTAssertTrue(first.waitForExistence(timeout: 8))
        first.tap()
        let check = app.buttons["手动核对本段次数"]
        XCTAssertTrue(check.waitForExistence(timeout: 8))
        check.tap()
        let entry = app.textFields["实际完成次数"]
        XCTAssertTrue(entry.waitForExistence(timeout: 8))
        entry.tap()
        entry.typeText("7")
        app.buttons["保存核对结果"].tap()
        XCTAssertTrue(app.buttons["videoSet.open"].waitForExistence(timeout: 10))
        app.navigationBars["训练录像"].buttons.firstMatch.tap()
        XCTAssertTrue(summary.waitForExistence(timeout: 10))
        XCTAssertEqual(summary.label, "3 段已有结果")
        XCTAssertTrue(filter.exists)
        let record = app.buttons["report.record.1"]
        XCTAssertTrue(record.waitForExistence(timeout: 8))
        XCTAssertTrue(first.label.contains("还没记组"), first.label)
        if !record.isHittable { app.swipeUp() }
        waitForVisibleAction(record)
        attachPreview("录像记组", in: app)
        record.tap()
        let save = app.buttons["videoSet.save"]
        waitForVisibleAction(save)
        app.navigationBars["计入本次训练"].buttons["取消"].tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 10))
        waitForVisibleAction(record)
        record.tap()
        waitForVisibleAction(save)
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 10))
        XCTAssertTrue(filter.waitForNonExistence(timeout: 10))
        XCTAssertFalse(record.exists)
        app.terminate()
        app.launch()
        openReport()
        XCTAssertTrue(summary.waitForExistence(timeout: 10))
        XCTAssertEqual(summary.label, "3 段已有结果")
        XCTAssertFalse(filter.exists)
        let more = app.buttons["展开其余 1 段"]
        if !more.isHittable { app.swipeUp() }
        waitForVisibleAction(more)
        more.tap()
        XCTAssertTrue(first.waitForExistence(timeout: 8))
        XCTAssertTrue(first.label.contains("本人核对"), first.label)
        XCTAssertTrue(first.label.contains("已记 7 次"), first.label)
        XCTAssertFalse(record.exists)
    }

    @MainActor
    func testSaveOnePhoneSetDuringWorkoutAndResumeWithoutDuplicates() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FITNESS_UI_TEST_ID"] = UUID().uuidString
        for key in ["FITNESS_UI_TEST_WINDOW", "FITNESS_UI_TEST_TEMPO", "FITNESS_UI_TEST_QUICK_SET",
                    "FITNESS_UI_TEST_DRAFT_SET"] { app.launchEnvironment[key] = "1" }
        func openAnalysis(_ sets: Int) {
            app.launch()
            let resume = app.buttons["workout.resume"]
            XCTAssertTrue(resume.waitForExistence(timeout: 20))
            let progress = app.staticTexts["today.progress"]
            XCTAssertTrue(progress.waitForExistence(timeout: 10))
            XCTAssertTrue(progress.label.contains("已存 1 段录像"), progress.label)
            if sets == 0 {
                XCTAssertFalse(progress.label.contains("已记"), progress.label)
            } else {
                XCTAssertTrue(progress.label.contains("已记 \(sets) 组"), progress.label)
            }
            waitForVisibleAction(resume)
            resume.tap()
            let library = app.buttons["查看或分析本次录像 · 1 段"]
            waitForVisibleAction(library)
            library.tap()
            let analysis = app.buttons["clip.library.analysis"]
            waitForVisibleAction(analysis)
            analysis.tap()
        }
        openAnalysis(0)
        let save = app.buttons["clip.draftSave"]
        let recorded = app.staticTexts["clip.draftRecorded"]
        XCTAssertTrue(save.waitForExistence(timeout: 12))
        XCTAssertTrue(save.label.contains("确认 3 次"), save.label)
        let edit = app.buttons["clip.draftEdit"]
        waitForVisibleAction(edit)
        edit.tap()
        XCTAssertTrue(app.textFields["clip.draftWeight"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.textFields["实际完成次数"].value as? String, "3")
        app.buttons["取消"].tap()
        waitForVisibleAction(save)
        attachPreview("训练中一键记组", in: app)
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 10))
        XCTAssertTrue(recorded.waitForExistence(timeout: 10))
        XCTAssertTrue(recorded.label.contains("3 次"), recorded.label)
        app.terminate()
        openAnalysis(1)
        XCTAssertTrue(recorded.waitForExistence(timeout: 12))
        XCTAssertFalse(save.exists)
        XCTAssertFalse(edit.exists)
    }

    @MainActor
    func testConfirmOnePhoneSetFromReportAndReopenWithoutDuplicates() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FITNESS_UI_TEST_ID"] = UUID().uuidString
        app.launchEnvironment["FITNESS_UI_TEST_WINDOW"] = "1"
        app.launchEnvironment["FITNESS_UI_TEST_TEMPO"] = "1"
        app.launchEnvironment["FITNESS_UI_TEST_QUICK_SET"] = "1"
        func openReport() {
            app.launch()
            let report = app.buttons["today.sessionReport"]
            XCTAssertTrue(report.waitForExistence(timeout: 20))
            if !report.isHittable { app.swipeUp() }
            waitForVisibleAction(report)
            report.tap()
            XCTAssertTrue(app.navigationBars["训练报告"].waitForExistence(timeout: 12))
        }
        openReport()
        let save = app.buttons["report.quickSet.1"]
        let row = app.buttons["report.clip.1"]
        let edit = app.buttons["report.verify.1"]
        XCTAssertTrue(save.waitForExistence(timeout: 12))
        XCTAssertTrue(save.label.contains("确认 3 次"))
        XCTAssertTrue(row.label.contains("还没记组"))
        XCTAssertTrue(edit.exists)
        XCTAssertFalse(app.staticTexts["report.suggestedSummary"].exists)
        waitForVisibleAction(save)
        attachPreview("一键记组前", in: app)
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 10))
        XCTAssertTrue(row.label.contains("已记 3 次"), row.label)
        XCTAssertFalse(app.navigationBars["核对录像次数"].exists)
        XCTAssertFalse(app.buttons["report.record.1"].exists)
        app.terminate()
        openReport()
        XCTAssertTrue(row.waitForExistence(timeout: 12))
        XCTAssertTrue(row.label.contains("已记 3 次"), row.label)
        XCTAssertFalse(save.exists)
        XCTAssertFalse(edit.exists)
        XCTAssertTrue(app.buttons["tempo.compare"].waitForExistence(timeout: 12))
        attachPreview("重开已记训练", in: app)
    }

    @MainActor
    func testHiddenAutomaticCountNeedsConfirmationAndAnExplicitSet() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FITNESS_UI_TEST_ID"] = UUID().uuidString
        app.launchEnvironment["FITNESS_UI_TEST_REPORT"] = "1"
        app.launchEnvironment["FITNESS_UI_TEST_SUGGESTION"] = "1"

        func openReport() {
            app.launch()
            let report = app.buttons["today.sessionReport"]
            XCTAssertTrue(report.waitForExistence(timeout: 20))
            if !report.isHittable { app.swipeUp() }
            report.tap()
            XCTAssertTrue(app.navigationBars["训练报告"].waitForExistence(timeout: 12))
        }
        openReport()
        let suggestion = app.staticTexts["report.suggestedSummary"]
        XCTAssertTrue(suggestion.waitForExistence(timeout: 10))
        let filter = app.switches["report.needsAction"].firstMatch
        let row = app.buttons["report.clip.1"]
        XCTAssertFalse(row.exists)
        if !filter.isHittable { app.swipeUp() }
        waitForVisibleAction(filter)
        filter.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        let verify = app.buttons["report.verify.1"]
        XCTAssertTrue(verify.waitForExistence(timeout: 8))
        if !verify.isHittable { app.swipeUp() }
        waitForVisibleAction(verify)
        let record = app.buttons["report.record.1"]
        XCTAssertFalse(record.exists)
        XCTAssertTrue(row.label.contains("自动识别 3 次"), row.label)
        attachPreview("自动计数待核对", in: app)
        verify.tap()
        let field = app.textFields["实际完成次数"]
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        XCTAssertEqual(field.value as? String, "3")
        app.navigationBars["核对录像次数"].buttons["取消"].tap()
        waitForVisibleAction(verify)
        XCTAssertFalse(record.exists)
        verify.tap()
        let confirm = app.buttons["保存核对结果"]
        waitForVisibleAction(confirm)
        confirm.tap()
        XCTAssertTrue(suggestion.waitForNonExistence(timeout: 10))
        waitForVisibleAction(record)
        XCTAssertTrue(row.label.contains("还没记组"), row.label)
        record.tap()
        let save = app.buttons["videoSet.save"]
        waitForVisibleAction(save)
        save.tap()
        XCTAssertTrue(filter.waitForNonExistence(timeout: 10))
        app.terminate()
        openReport()
        let more = app.buttons["展开其余 1 段"]
        XCTAssertTrue(more.waitForExistence(timeout: 10))
        if !more.isHittable { app.swipeUp() }
        waitForVisibleAction(more)
        more.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertTrue(row.label.contains("已记 3 次"), row.label)
        XCTAssertFalse(suggestion.exists)
        XCTAssertFalse(verify.exists)
        XCTAssertFalse(record.exists)
    }

    @MainActor
    func testManageShopsAfterAllMealsWithoutOrderingOrChangingDeliveryCity() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FITNESS_UI_TEST_ID"] = UUID().uuidString
        app.launchEnvironment["FITNESS_UI_TEST_SHOPS"] = "1"

        let harbin = app.segmentedControls.buttons["哈尔滨"]
        let beijing = app.segmentedControls.buttons["北京"]
        let tofu = app.buttons["shop.edit.tofu"]
        let reason = app.staticTexts["shop.reason.tofu"]
        let tofuOrder = app.buttons["shop.order.tofu"]
        let chickenOrder = app.buttons["shop.order.chicken"]

        func openDirectory() {
            app.launch()
            let tab = app.tabBars.buttons["饮食"]
            waitForVisibleAction(tab)
            tab.tap()
            XCTAssertTrue(app.staticTexts["meal.actual"].waitForExistence(timeout: 20))
            let directory = app.buttons["meal.shops"]
            XCTAssertTrue(directory.waitForExistence(timeout: 15))
            if !directory.isHittable { app.swipeUp() }
            waitForVisibleAction(directory)
            directory.tap()
            XCTAssertTrue(app.navigationBars["常点店铺"].waitForExistence(timeout: 15))
            XCTAssertTrue(harbin.waitForExistence(timeout: 10))
            XCTAssertTrue(harbin.isSelected)
            XCTAssertTrue(chickenOrder.waitForExistence(timeout: 10))
        }

        func checkBlockedTofu() {
            XCTAssertTrue(tofu.waitForExistence(timeout: 10))
            XCTAssertTrue(reason.waitForExistence(timeout: 10))
            XCTAssertTrue(reason.label.contains("大豆"), reason.label)
            XCTAssertFalse(tofuOrder.exists)
        }

        func checkBeijing() {
            waitForVisibleAction(beijing)
            beijing.tap()
            checkBlockedTofu()
            XCTAssertTrue(beijing.isSelected)
            XCTAssertFalse(chickenOrder.exists)
        }

        openDirectory()
        checkBlockedTofu()
        attachPreview("常点店铺管理", in: app)
        if !tofu.isHittable { app.swipeUp() }
        waitForVisibleAction(tofu)
        tofu.tap()
        let remove = app.buttons["shop.remove"]
        XCTAssertTrue(remove.waitForExistence(timeout: 15))
        if !remove.isHittable { app.swipeUp() }
        waitForVisibleAction(remove)
        remove.tap()
        let confirm = app.buttons["确认移除"]
        waitForVisibleAction(confirm)
        confirm.tap()
        XCTAssertTrue(remove.waitForNonExistence(timeout: 15))
        XCTAssertTrue(tofu.waitForNonExistence(timeout: 10))
        XCTAssertTrue(chickenOrder.waitForExistence(timeout: 10))
        checkBeijing()

        // Inspecting another city's list must not switch the preferred delivery city.
        app.terminate()
        openDirectory()
        XCTAssertFalse(tofu.exists)
        XCTAssertFalse(reason.exists)
        checkBeijing()
    }

    @MainActor
    func testBreakfastDiaryCanBeSavedReopenedAndRemoved() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FITNESS_UI_TEST_ID"] = UUID().uuidString
        app.launch()
        skipWelcome(in: app)
        func openBreakfast() {
            let tab = app.tabBars.buttons["饮食"]
            waitForVisibleAction(tab)
            tab.tap()
            let breakfast = app.buttons["mealTab.早餐"]
            waitForVisibleAction(breakfast)
            breakfast.tap()
            XCTAssertTrue(breakfast.isSelected)
        }
        func edit() {
            let entry = app.buttons["mealDiary.早餐"]
            waitForVisibleAction(entry)
            entry.tap()
            XCTAssertTrue(app.navigationBars["记录早餐"].waitForExistence(timeout: 25))
        }
        let card = app.staticTexts["meal.actual"]
        let recommendation = app.staticTexts["meal.suggestion"]
        let title = app.navigationBars["记录早餐"]
        openBreakfast()
        XCTAssertTrue(recommendation.waitForExistence(timeout: 15))
        attachPreview("早餐搭配", in: app)
        let choose = app.buttons["meal.choose"]
        waitForVisibleAction(choose)
        choose.tap()
        let egg = app.buttons["mealOption.egg"]
        waitForVisibleAction(egg)
        egg.tap()
        XCTAssertTrue(app.navigationBars["换一份早餐"].waitForNonExistence(timeout: 25))
        XCTAssertEqual(recommendation.label, "鸡蛋玉米早餐")
        edit()
        XCTAssertFalse(app.buttons["删除这餐记录"].exists)
        let save = app.buttons["meal.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        XCTAssertFalse(save.isEnabled)
        let field = app.textViews["meal.actualField"]
        waitForVisibleAction(field)
        field.tap()
        field.typeText("Oats 42")
        waitForVisibleAction(save)
        XCTAssertEqual(field.value as? String, "Oats 42")
        let keyboard = app.keyboards.firstMatch
        if keyboard.exists, !keyboard.frame.isEmpty {
            XCTAssertLessThanOrEqual(save.frame.maxY, keyboard.frame.minY + 1)
        }
        save.tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 25))
        XCTAssertTrue(card.waitForExistence(timeout: 20))
        XCTAssertEqual(card.label, "Oats 42")
        XCTAssertFalse(recommendation.exists)
        XCTAssertFalse(app.staticTexts["meal.protein"].exists)
        XCTAssertFalse(choose.exists)
        XCTAssertFalse(app.buttons["北京"].exists)
        app.terminate()
        app.launch()
        openBreakfast()
        XCTAssertTrue(card.waitForExistence(timeout: 20))
        XCTAssertEqual(card.label, "Oats 42")
        edit()
        waitForVisibleAction(field)
        XCTAssertEqual(field.value as? String, "Oats 42")
        let remove = app.buttons["删除这餐记录"]
        waitForVisibleAction(remove)
        remove.tap()
        app.buttons["删除记录"].tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 25))
        XCTAssertTrue(recommendation.waitForExistence(timeout: 20))
        XCTAssertEqual(recommendation.label, "鸡蛋玉米早餐")
        XCTAssertFalse(card.exists)
    }

    @MainActor
    func testLocalJournalCanOpenCommunityDraftAndReturnWithoutPublishing() {
        let app = XCUIApplication()
        app.launchEnvironment["FITNESS_UI_TEST_ID"] = UUID().uuidString
        app.launch()
        skipWelcome(in: app)
        app.tabBars.buttons["社区"].tap()
        app.buttons["本机手记"].tap()
        app.buttons["写一条训练心得"].tap()
        let text = app.textViews["训练心得"]
        text.tap()
        text.typeText("Today")
        let save = app.buttons["保存到本机"]
        if !save.isHittable { app.swipeUp() }
        save.tap()
        XCTAssertTrue(app.staticTexts["Today"].waitForExistence(timeout: 10))
        app.buttons["journal.options"].tap()
        app.buttons["发到社区"].tap()
        XCTAssertTrue(app.navigationBars["发布训练心得"].waitForExistence(timeout: 10))
        app.navigationBars.buttons["完成"].tap()
        XCTAssertTrue(app.staticTexts["Today"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testBodyweightSquatKeepsItsNameAndNeverOpensBarbellAnalysis() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FITNESS_UI_TEST_ID"] = UUID().uuidString
        app.launchEnvironment["FITNESS_UI_TEST_CAPTURE_SAVE"] = "1"
        app.launchEnvironment["FITNESS_UI_TEST_PLANNED_TODAY"] = "1"
        app.launch()
        let start = app.buttons["today.start"]
        waitForVisibleAction(start)
        start.tap()
        let capture = app.buttons["选择拍摄方式"]
        XCTAssertTrue(capture.waitForExistence(timeout: 15))
        if !capture.isHittable { app.swipeUp() }
        waitForVisibleAction(capture)
        capture.tap()
        let source = app.buttons["capture.source.手机三脚架"]
        waitForVisibleAction(source)
        XCTAssertTrue(app.staticTexts["capture.movement"].label.contains("徒手深蹲"))
        source.tap()
        let save = app.buttons["capture.fixture"]
        waitForVisibleAction(save)
        checkCameraControls(in: app)
        let picker = app.buttons["capture.template"]
        waitForVisibleAction(picker)
        picker.tap()
        let manual = app.buttons["徒手深蹲 · 仅录像"]
        XCTAssertTrue(manual.waitForExistence(timeout: 10))
        manual.tap()
        XCTAssertTrue(app.staticTexts["capture.manualGuide"].waitForExistence(timeout: 10))
        save.tap()
        let playback = app.buttons["capture.playback"]
        XCTAssertTrue(playback.waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["capture.saved"].label.contains("徒手深蹲"))
        XCTAssertFalse(app.navigationBars["点选自己"].exists)
        XCTAssertFalse(app.buttons["capture.manual"].exists)
        let loaded = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "录像预览"), object: playback)
        XCTAssertEqual(XCTWaiter.wait(for: [loaded], timeout: 20), .completed)
        XCTAssertTrue(playback.label.contains("徒手深蹲"))
        attachPreview("徒手深蹲仅回看", in: app)
        playback.tap()
        XCTAssertTrue(app.navigationBars["回看训练"].waitForExistence(timeout: 15))
        app.navigationBars["回看训练"].buttons.firstMatch.tap()
        let done = app.buttons["capture.done"]
        XCTAssertTrue(done.waitForExistence(timeout: 10))
        XCTAssertEqual(done.label, "返回记组")
        waitForVisibleAction(done)
        done.tap()
        let finish = app.navigationBars.buttons["workout.finish"]
        waitForVisibleAction(finish)
        finish.tap()
        let summary = app.staticTexts["report.videoSummary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 20))
        XCTAssertEqual(summary.label, "1 段仅回看")
        let clip = app.buttons["report.clip.1"]
        XCTAssertTrue(clip.waitForExistence(timeout: 10))
        XCTAssertTrue(clip.label.contains("徒手深蹲"), clip.label)
        XCTAssertFalse(app.buttons["report.verify.1"].exists)
        XCTAssertFalse(app.buttons["tempo.open"].exists)
        let timing = app.buttons["report.wait"]
        XCTAssertTrue(timing.waitForExistence(timeout: 12))
        for _ in 0..<5 where !timing.isHittable { app.swipeUp() }
        waitForVisibleAction(timing)
        timing.tap()
        let ready = app.descendants(matching: .any).matching(identifier: "report.readyTime").firstMatch
        XCTAssertTrue(ready.waitForExistence(timeout: 10))
        XCTAssertTrue(ready.label.contains("摘要就绪") && ready.label.contains("秒"), ready.label)
        print("FITNESS_RECAP_AFTER_CAPTURE " + ready.label)
        app.swipeUp()
        attachPreview("报告用时", in: app)
    }

    @MainActor
    func testTrainingPhotoSelectsMeUntilUnlockedWithoutSubmittingAnAnalysis() {
        checkTrainingPhoto(laneChange: false)
    }

    @MainActor
    func testLaneChangeRequiresManualSelectionBeforeAnalysis() {
        checkTrainingPhoto(laneChange: true)
    }

    @MainActor
    func testTimedTripodCancelsThenReturnsTwoSeparateReports() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FITNESS_UI_TEST_ID"] = UUID().uuidString
        app.launchEnvironment["FITNESS_UI_TEST_CAPTURE_SAVE"] = "1"
        app.launchEnvironment["FITNESS_UI_TEST_PLANNED_TODAY"] = "1"
        app.launchEnvironment["FITNESS_UI_TEST_CAPTURE_SQUAT"] = "1"
        app.launchEnvironment["FITNESS_UI_TEST_PHOTO"] = "1"
        app.launchEnvironment["FITNESS_UI_TEST_TIMER"] = "1"
        app.launch()
        let start = app.buttons["today.start"]
        waitForVisibleAction(start, timeout: 55)
        start.tap()
        let capture = app.buttons["选择拍摄方式"]
        XCTAssertTrue(capture.waitForExistence(timeout: 25))
        if !capture.isHittable { app.swipeUp() }
        waitForVisibleAction(capture)
        capture.tap()
        let phone = app.buttons["capture.source.手机三脚架"]
        waitForVisibleAction(phone)
        phone.tap()

        let lock = app.buttons["capture.lockPhoto"]
        let timed = app.buttons["photo.timed"]
        let stop = app.buttons["capture.cancelTimer"]
        let again = app.buttons["capture.timed"]
        let report = app.staticTexts["clip.countingHeadline"]
        waitForVisibleAction(lock)
        lock.tap()
        waitForVisibleAction(timed)
        let retake = app.buttons["photo.again"]
        let lockOnly = app.buttons["photo.confirm"]
        waitForVisibleAction(retake)
        waitForVisibleAction(lockOnly)
        XCTAssertFalse(retake.frame.intersects(timed.frame))
        XCTAssertFalse(lockOnly.frame.intersects(timed.frame))
        XCTAssertFalse(app.buttons["pose.person.1"].exists)
        retake.tap()
        waitForVisibleAction(timed)
        waitForVisibleAction(lockOnly)
        lockOnly.tap()
        waitForVisibleAction(again)
        XCTAssertFalse(stop.exists)
        app.buttons["capture.releasePhoto"].tap()
        waitForVisibleAction(lock)
        lock.tap()
        waitForVisibleAction(timed)
        attachPreview("单人确认和延时开拍", in: app)
        timed.tap()
        waitForVisibleAction(stop, timeout: 4)
        stop.tap()
        waitForVisibleAction(again)
        XCTAssertFalse(report.waitForExistence(timeout: 9))
        XCTAssertFalse(app.navigationBars["训练录像分析"].exists)
        for number in 1...2 {
            if number == 1 {
                let release = app.buttons["capture.releasePhoto"]
                waitForVisibleAction(release)
                release.tap()
                waitForVisibleAction(lock)
                lock.tap()
                waitForVisibleAction(timed)
                timed.tap()
            } else {
                waitForVisibleAction(again)
                again.tap()
            }
            waitForVisibleAction(stop, timeout: 4)
            attachPreview("第" + String(number) + "组回位倒计时", in: app)
            XCTAssertFalse(report.exists)
            XCTAssertTrue(report.waitForExistence(timeout: 90))
            XCTAssertEqual(report.label, "所选片段识别到 3 次完整往返")
            XCTAssertFalse(app.buttons["clip.analyzeSelected"].exists)
            let save = app.buttons["clip.draftSave"]
            waitForVisibleAction(save)
            XCTAssertFalse(app.staticTexts["clip.draftRecorded"].exists)
            save.tap()
            XCTAssertTrue(app.staticTexts["clip.draftRecorded"].waitForExistence(timeout: 15))
            if number == 1 {
                let next = app.buttons["capture.next"]
                waitForVisibleAction(next)
                next.tap()
                waitForVisibleAction(again)
                XCTAssertFalse(report.exists)
            }
        }
    }

    @MainActor
    func testTripodLocksAndReleasesPhotoWithoutLeavingThePreview() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FITNESS_UI_TEST_ID"] = UUID().uuidString
        app.launchEnvironment["FITNESS_UI_TEST_CAPTURE_SAVE"] = "1"
        app.launchEnvironment["FITNESS_UI_TEST_PLANNED_TODAY"] = "1"
        app.launchEnvironment["FITNESS_UI_TEST_CAPTURE_SQUAT"] = "1"
        app.launchEnvironment["FITNESS_UI_TEST_PHOTO"] = "1"
        app.launch()
        let start = app.buttons["today.start"]
        waitForVisibleAction(start, timeout: 55)
        start.tap()
        let capture = app.buttons["选择拍摄方式"]
        XCTAssertTrue(capture.waitForExistence(timeout: 25))
        if !capture.isHittable { app.swipeUp() }
        waitForVisibleAction(capture)
        capture.tap()
        let phone = app.buttons["capture.source.手机三脚架"]
        waitForVisibleAction(phone)
        phone.tap()
        let lock = app.buttons["capture.lockPhoto"]
        let release = app.buttons["capture.releasePhoto"]
        let confirm = app.buttons["photo.confirm"]
        let cancel = app.buttons["photo.cancel"]
        waitForVisibleAction(lock)
        attachPreview("取景页拍照锁定", in: app)
        lock.tap()
        guard confirm.waitForExistence(timeout: 35) else {
            attachPreview("取景页拍照启动失败", in: app)
            let issue = app.staticTexts["photo.issue"]
            XCTFail(issue.exists ? issue.label : (app.buttons["photo.take"].exists ?
                "取景页点击锁定后仍然要求再拍照" : "取景页拍照未进入确认"))
            return
        }
        waitForVisibleAction(confirm)
        waitForVisibleAction(cancel)
        cancel.tap()
        waitForVisibleAction(lock)
        XCTAssertFalse(release.exists)
        lock.tap()
        waitForVisibleAction(confirm)
        XCTAssertTrue(app.descendants(matching: .any)["photo.solo"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["pose.person.1"].exists)
        confirm.tap()
        waitForVisibleAction(release)
        XCTAssertFalse(lock.exists)
        attachPreview("锁定后留在三脚架取景", in: app)
        release.tap()
        waitForVisibleAction(lock)
        XCTAssertFalse(release.exists)
        lock.tap()
        waitForVisibleAction(confirm)
        confirm.tap()
        waitForVisibleAction(release)
        let save = app.buttons["capture.fixture"]
        waitForVisibleAction(save)
        save.tap()
        let count = app.staticTexts["clip.countingHeadline"]
        XCTAssertTrue(count.waitForExistence(timeout: 90))
        XCTAssertEqual(count.label, "所选片段识别到 3 次完整往返")
        XCTAssertFalse(app.buttons["clip.analyzeSelected"].exists)
        XCTAssertTrue(app.buttons["clip.draftSave"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.staticTexts["clip.draftRecorded"].exists)
    }

    @MainActor
    func testFinishAndAnalyzeStartsEachLockedPhoneSetWithoutPickingAgain() {
        checkTrainingPhoto(laneChange: false, direct: true)
    }

    @MainActor
    private func checkTrainingPhoto(laneChange: Bool, direct: Bool = false) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FITNESS_UI_TEST_ID"] = UUID().uuidString
        app.launchEnvironment["FITNESS_UI_TEST_CAPTURE_SAVE"] = "1"
        app.launchEnvironment["FITNESS_UI_TEST_PLANNED_TODAY"] = "1"
        app.launchEnvironment["FITNESS_UI_TEST_CAPTURE_SQUAT"] = "1"
        app.launchEnvironment["FITNESS_UI_TEST_PHOTO"] = "1"
        if laneChange { app.launchEnvironment["FITNESS_UI_TEST_LANE_CHANGE"] = "1" }
        if !direct && !laneChange { app.launchEnvironment["FITNESS_UI_TEST_SAVE_ONLY"] = "1" }
        app.launch()
        let start = app.buttons["today.start"]
        waitForVisibleAction(start)
        start.tap()
        func openCapture() {
            let capture = app.buttons["选择拍摄方式"]
            XCTAssertTrue(capture.waitForExistence(timeout: 12))
            if !capture.isHittable { app.swipeUp() }
            waitForVisibleAction(capture)
            capture.tap()
        }
        openCapture()
        let open = app.buttons["photo.open"]
        waitForVisibleAction(open)
        open.tap()
        let take = app.buttons["photo.take"]
        waitForVisibleAction(take)
        take.tap()
        let confirm = app.buttons["photo.confirm"]
        waitForVisibleAction(confirm)
        let person = app.buttons["pose.person.1"].firstMatch
        XCTAssertEqual(person.value as? String, "已选中")
        if !laneChange { attachPreview("确认训练照", in: app) }
        confirm.tap()
        let unlock = app.buttons["photo.unlock"]
        let issue = app.staticTexts["photo.issue"]
        if !unlock.waitForExistence(timeout: 20) {
            attachPreview("训练照未能锁定", in: app)
            XCTFail(issue.exists ? issue.label : "训练照确认后没有出现解除锁定按钮")
            return
        }
        waitForVisibleAction(unlock)
        if !laneChange { attachPreview("训练前锁定本人", in: app) }
        let phone = app.buttons["capture.source.手机三脚架"]
        waitForVisibleAction(phone)
        phone.tap()
        let coach = app.buttons["voice.toggle"]
        waitForVisibleAction(coach)
        coach.tap()
        let warning = app.staticTexts["voice.message"]
        XCTAssertTrue(warning.waitForExistence(timeout: 8))
        XCTAssertEqual(warning.label, "请先连接耳机")
        if !laneChange { attachPreview("耳机语音教练", in: app) }
        let save = app.buttons["capture.fixture"]
        waitForVisibleAction(save)
        save.tap()
        let matched = app.staticTexts["photo.matched"]
        let analyze = app.buttons["clip.analyzeSelected"]
        if laneChange {
            let manual = app.staticTexts["photo.manual"]
            XCTAssertTrue(manual.waitForExistence(timeout: 25))
            XCTAssertTrue(person.waitForExistence(timeout: 10))
            XCTAssertEqual(person.value as? String, "未选中")
            XCTAssertFalse(matched.exists)
            XCTAssertFalse(analyze.exists)
            attachPreview("换位后重新点选", in: app)
            if !person.isHittable { app.swipeUp() }
            waitForVisibleAction(person)
            person.tap()
            XCTAssertTrue(analyze.waitForExistence(timeout: 10))
            XCTAssertEqual(analyze.label, "分析选中的训练者")
            XCTAssertFalse(matched.exists)
            return
        }
        if direct {
            let report = app.navigationBars["训练录像分析"]
            for round in 1...2 {
                XCTAssertTrue(report.waitForExistence(timeout: 30))
                XCTAssertFalse(analyze.exists)
                XCTAssertFalse(matched.exists)
                XCTAssertFalse(app.buttons["capture.review"].exists)
                XCTAssertFalse(app.buttons["videoSet.open"].exists)
                // Landing on this page also happens when Vision fails. Require
                // a new completed result and a confirmation action for each set.
                let count = app.staticTexts["clip.countingHeadline"]
                guard count.waitForExistence(timeout: 70) else {
                    attachPreview("未生成完整报告第" + String(round) + "组", in: app)
                    XCTFail("第 " + String(round) + " 组没有生成分析结果")
                    return
                }
                XCTAssertEqual(count.label, "所选片段识别到 3 次完整往返")
                let confirmSet = app.buttons["clip.draftSave"]
                XCTAssertTrue(confirmSet.waitForExistence(timeout: 15))
                let recorded = app.staticTexts["clip.draftRecorded"]
                XCTAssertFalse(recorded.exists)
                attachPreview("停止即分析第" + String(round) + "组", in: app)
                if round == 1 {
                    XCTAssertEqual(confirmSet.label, "确认 3 次，保存这组")
                    let edit = app.buttons["clip.draftEdit"]
                    waitForVisibleAction(edit)
                    edit.tap()
                    let weight = app.textFields["clip.draftWeight"]
                    waitForVisibleAction(weight)
                    XCTAssertEqual(app.textFields["实际完成次数"].value as? String, "3")
                    weight.tap()
                    weight.typeText("40")
                    let apply = app.buttons["clip.draftSaveEdited"]
                    waitForVisibleAction(apply)
                    apply.tap()
                } else {
                    XCTAssertEqual(confirmSet.label, "沿用上组 40 kg，记 3 次")
                    waitForVisibleAction(confirmSet)
                    confirmSet.tap()
                }
                guard recorded.waitForExistence(timeout: 20) else {
                    attachPreview("未能保存第" + String(round) + "组", in: app)
                    XCTFail("没有看到本组已记入训练")
                    return
                }
                XCTAssertTrue(recorded.label.contains("3 次 · 40 kg"), recorded.label)
                XCTAssertFalse(confirmSet.exists)
                if round == 1 {
                    let next = app.buttons["capture.next"]
                    waitForVisibleAction(next)
                    next.tap()
                    waitForVisibleAction(save)
                    checkCameraControls(in: app)
                    attachPreview("第二组开拍前", in: app)
                    XCTAssertFalse(report.exists)
                    save.tap()
                }
            }
            let done = app.buttons["capture.done"]
            waitForVisibleAction(done)
            done.tap()
            let finish = app.navigationBars.buttons["workout.finish"]
            waitForVisibleAction(finish)
            finish.tap()
            let summary = app.staticTexts["report.videoSummary"]
            XCTAssertTrue(summary.waitForExistence(timeout: 25))
            XCTAssertEqual(summary.label, "2 段已有结果")
            app.terminate()
            app.launch()
            let history = app.buttons["today.sessionReport"]
            waitForVisibleAction(history, timeout: 55)
            XCTAssertFalse(app.buttons["workout.resume"].exists)
            history.tap()
            XCTAssertTrue(summary.waitForExistence(timeout: 25))
            XCTAssertEqual(summary.label, "2 段已有结果")
            let savedSets = app.staticTexts.matching(NSPredicate(format: "label == %@", "3 次 · 40 kg"))
            for _ in 0..<5 where savedSets.count < 2 { app.swipeUp() }
            XCTAssertEqual(savedSets.count, 2)
            XCTAssertEqual(app.buttons.matching(identifier: "report.correctSet").count, 2)
            attachPreview("重开后两组重量", in: app)
            return
        }
        XCTAssertTrue(matched.waitForExistence(timeout: 20))
        XCTAssertEqual(person.value as? String, "已选中")
        XCTAssertTrue(analyze.waitForExistence(timeout: 10))
        XCTAssertEqual(analyze.label, "是我，分析这组")
        XCTAssertFalse(app.buttons["capture.review"].exists)
        attachPreview("按训练照选人", in: app)
        let next = app.buttons["capture.next"]
        waitForVisibleAction(next)
        next.tap()
        waitForVisibleAction(save)
        XCTAssertFalse(matched.exists)
        save.tap()
        XCTAssertTrue(matched.waitForExistence(timeout: 20))
        XCTAssertEqual(person.value as? String, "已选中")
        XCTAssertEqual(analyze.label, "是我，分析这组")
        XCTAssertFalse(app.buttons["capture.review"].exists)
        attachPreview("连拍第二组", in: app)
        if !person.isHittable { app.swipeUp() }
        waitForVisibleAction(person)
        person.tap()
        XCTAssertTrue(analyze.waitForNonExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["photo.manual"].waitForExistence(timeout: 8))
        let done = app.buttons["capture.done"]
        waitForVisibleAction(done)
        done.tap()
        openCapture()
        waitForVisibleAction(unlock)
        unlock.tap()
        waitForVisibleAction(open)
        phone.tap()
        waitForVisibleAction(save)
        save.tap()
        XCTAssertTrue(person.waitForExistence(timeout: 20))
        XCTAssertEqual(person.value as? String, "未选中")
        XCTAssertFalse(matched.exists)
        XCTAssertFalse(analyze.exists)
        attachPreview("解锁后第三组", in: app)
    }

    @MainActor
    func testSavedPhoneSetsAndImportedMovieOpenSelectionWithoutCountingForMe() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FITNESS_UI_TEST_ID"] = UUID().uuidString
        app.launchEnvironment["FITNESS_UI_TEST_CAPTURE_SAVE"] = "1"
        app.launchEnvironment["FITNESS_UI_TEST_PLANNED_TODAY"] = "1"
        app.launchEnvironment["FITNESS_UI_TEST_CAPTURE_SQUAT"] = "1"
        app.launch()
        let start = app.buttons["today.start"]
        waitForVisibleAction(start)
        start.tap()

        func open(_ source: String) {
            let capture = app.buttons["选择拍摄方式"]
            XCTAssertTrue(capture.waitForExistence(timeout: 12))
            if !capture.isHittable { app.swipeUp() }
            waitForVisibleAction(capture)
            capture.tap()
            let button = app.buttons["capture.source." + source]
            waitForVisibleAction(button)
            button.tap()
        }
        func review(_ button: XCUIElement) {
            waitForVisibleAction(button)
            button.tap()
            XCTAssertTrue(app.navigationBars["点选自己"].waitForExistence(timeout: 20))
            XCTAssertTrue(app.staticTexts["clip.attached"].waitForExistence(timeout: 10))
            XCTAssertTrue(app.staticTexts["clip.range"].waitForExistence(timeout: 12))
            XCTAssertFalse(app.buttons["clip.analyzeSelected"].exists)
            XCTAssertFalse(app.buttons["capture.review"].exists)
        }
        let save = app.buttons["capture.fixture"]
        open("手机三脚架")
        review(save)
        let next = app.buttons["capture.next"]
        waitForVisibleAction(next)
        next.tap()
        review(save)
        let done = app.buttons["capture.done"]
        waitForVisibleAction(done)
        XCTAssertEqual(done.label, "稍后再选")
        done.tap()
        XCTAssertTrue(app.navigationBars["训练中"].waitForExistence(timeout: 12))
        open("自购设备")
        review(app.buttons["capture.importFixture"])
        let manual = app.buttons["capture.manual"]
        XCTAssertTrue(manual.waitForExistence(timeout: 12))
        if !app.images["clip.startPreview"].waitForExistence(timeout: 4) {
            XCTAssertTrue(app.buttons["pose.person.1"].exists || app.buttons["clip.retryFrame"].exists ||
                          app.descendants(matching: .any)["clip.startPreview"].exists)
        }
        attachPreview("录像保存后选人", in: app)
        if !manual.isHittable { app.swipeUp() }
        waitForVisibleAction(manual)
        manual.tap()
        XCTAssertTrue(app.textFields["实际完成次数"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["回看整段录像"].exists)
        app.navigationBars["核对录像次数"].buttons["取消"].tap()
        waitForVisibleAction(done)
        done.tap()
        XCTAssertTrue(app.navigationBars["训练中"].waitForExistence(timeout: 12))
        app.terminate()
        app.launch()
        let status = app.staticTexts["today.progress"]
        XCTAssertTrue(status.waitForExistence(timeout: 20))
        // A workout with no sets shows only the saved-clip count, without
        // a set summary. Verify the three pending selections in its report.
        XCTAssertEqual(status.label, "已存 3 段录像")
        app.buttons["workout.resume"].tap()
        let finish = app.navigationBars.buttons["workout.finish"]
        waitForVisibleAction(finish)
        finish.tap()
        let summary = app.staticTexts["report.videoSummary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 15))
        XCTAssertEqual(summary.label, "3 段待选人")
        XCTAssertFalse(app.navigationBars["点选自己"].exists)
    }

    @MainActor
    func testExternalCameraSourcesOpenFromActiveWorkout() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FITNESS_UI_TEST_ID"] = UUID().uuidString
        app.launch()
        skipWelcome(in: app)
        app.tabBars.buttons["训练"].tap()
        app.buttons["training.openWorkout"].tap()
        let capture = app.buttons["选择拍摄方式"]
        XCTAssertTrue(capture.waitForExistence(timeout: 10))
        if !capture.isHittable { app.swipeUp() }
        capture.tap()
        app.buttons["capture.source.合作健身房"].tap()
        XCTAssertTrue(app.buttons["扫描工位二维码"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["录像将附到本次训练，完成后可从训练报告回看。"].exists)
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = "工位录像入口"
        picture.lifetime = .keepAlways
        add(picture)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["capture.source.自购设备"].tap()
        XCTAssertTrue(app.buttons["扫描设备二维码"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["从文件导入录像"].exists)
        app.buttons["设备怎样显示二维码？"].tap()
        XCTAssertTrue(app.buttons["分享设备设置页"].exists)
        app.buttons["设备怎样显示二维码？"].tap()
        let pair = "https://fitness-calendar-training.zhw445611.chatgpt.site/#pair/" +
            UUID().uuidString.lowercased() + "/" + UUID().uuidString.lowercased()
        UIPasteboard.general.string = pair
        let paste = app.descendants(matching: .any).matching(identifier: "station.pasteInvitation").firstMatch
        XCTAssertTrue(paste.waitForExistence(timeout: 10))
        paste.tap()
        XCTAssertTrue(app.navigationBars["工位取景"].waitForExistence(timeout: 10))
        app.buttons["退出工位"].tap()
        XCTAssertTrue(app.buttons["扫描设备二维码"].waitForExistence(timeout: 10))
        UIPasteboard.general.string = pair + "/legpress"
        paste.tap()
        XCTAssertTrue(app.navigationBars["腿举 · 工位取景"].waitForExistence(timeout: 10))
        app.buttons["退出工位"].tap()
        XCTAssertTrue(app.buttons["扫描设备二维码"].waitForExistence(timeout: 10))
    }
    @MainActor
    func testRecordedSetSurvivesTerminationAndCanFinishFromToday() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FITNESS_UI_TEST_ID"] = UUID().uuidString
        app.launch()
        skipWelcome(in: app)
        app.tabBars.buttons["训练"].tap()
        app.buttons["training.openWorkout"].tap()
        let name = app.textFields["动作名称"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Squat\n")
        let weight = app.textFields["workout.weight"]
        weight.tap()
        weight.typeText("32.5")
        XCTAssertEqual(weight.value as? String, "32.5")
        let record = app.buttons["记录一组"]
        for _ in 0..<4 where !record.isHittable { app.swipeUp() }
        XCTAssertTrue(record.isHittable)
        record.tap()
        XCTAssertTrue(app.staticTexts["已完成 1 组"].exists)
        app.terminate()
        app.launch()
        let resume = app.buttons["workout.resume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 15))
        let progress = app.staticTexts["today.progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: 10))
        XCTAssertTrue(progress.label.contains("Squat"))
        XCTAssertTrue(progress.label.contains("1 组"))
        attachPreview("首页 · 训练中", in: app)
        resume.tap()
        XCTAssertTrue(app.staticTexts["已完成 1 组"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["本组重量"].exists)
        XCTAssertTrue(app.staticTexts["kg"].exists)
        XCTAssertEqual(weight.value as? String, "32.5")
        let restMore = app.buttons["workout.restMore"]
        for _ in 0..<3 where !restMore.isHittable { app.swipeUp() }
        XCTAssertTrue(restMore.isHittable)
        restMore.tap()
        attachPreview("记组与休息", in: app)
        app.buttons["workout.skipRest"].tap()
        XCTAssertTrue(restMore.waitForNonExistence(timeout: 5))
        let editDraft = app.buttons["workout.correctSet"].firstMatch
        for _ in 0..<3 where !editDraft.isHittable { app.swipeUp() }
        XCTAssertTrue(editDraft.isHittable)
        editDraft.tap()
        let draftAmount = app.textFields["report.correctAmount"]
        XCTAssertTrue(draftAmount.waitForExistence(timeout: 10))
        draftAmount.tap()
        draftAmount.typeText(XCUIKeyboardKey.delete.rawValue + "7")
        app.buttons["保存更正"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "workout.correctSet", "7 次")).firstMatch.waitForExistence(timeout: 10))
        let finish = app.navigationBars.buttons["workout.finish"]
        XCTAssertTrue(finish.isHittable)
        finish.tap()
        XCTAssertTrue(app.navigationBars["训练报告"].waitForExistence(timeout: 10))
        let correct = app.buttons["report.correctSet"].firstMatch
        if !correct.isHittable { app.swipeUp() }
        XCTAssertTrue(correct.waitForExistence(timeout: 10))
        correct.tap()
        let correctedWeight = app.textFields["report.correctWeight"]
        XCTAssertTrue(correctedWeight.waitForExistence(timeout: 10))
        correctedWeight.tap()
        let previousWeight = try XCTUnwrap(correctedWeight.value as? String)
        correctedWeight.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: previousWeight.count) + "37.5")
        app.buttons["保存更正"].tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "37.5 kg")).firstMatch.waitForExistence(timeout: 10))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["我的"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["workout.resume"].exists)
        let savedReport = app.buttons["today.sessionReport"]
        XCTAssertTrue(savedReport.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["today.progress"].exists)
        attachPreview("首页 · 已完成", in: app)
        savedReport.tap()
        XCTAssertTrue(app.navigationBars["训练报告"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "37.5 kg")).firstMatch.waitForExistence(timeout: 10))
        app.navigationBars["训练报告"].buttons.firstMatch.tap()
        app.tabBars.buttons["训练"].tap()
        app.buttons["training.openWorkout"].tap()
        name.tap()
        name.typeText("Squat\n")
        let history = app.buttons["workout.history"]
        XCTAssertTrue(history.waitForExistence(timeout: 10))
        history.tap()
        XCTAssertTrue(app.navigationBars["Squat历史"].waitForExistence(timeout: 10))
        app.buttons["history.useSet"].tap()
        XCTAssertTrue(weight.waitForExistence(timeout: 10))
        XCTAssertEqual(weight.value as? String, "37.5")
        XCTAssertFalse(app.staticTexts["已完成 1 组"].exists)
        app.buttons["记录一组"].tap()
        XCTAssertTrue(app.staticTexts["已完成 1 组"].waitForExistence(timeout: 10))

        finish.tap()
        XCTAssertTrue(app.navigationBars["训练报告"].waitForExistence(timeout: 10))
        let historyFromReport = app.buttons["查看Squat动作历史"]
        for _ in 0..<3 where !historyFromReport.isHittable { app.swipeUp() }
        XCTAssertTrue(historyFromReport.isHittable)
        historyFromReport.tap()
        let historyBar = app.navigationBars["Squat历史"]
        XCTAssertTrue(historyBar.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["最近 2 次"].exists)
        app.buttons["单组最高负重"].tap()
        XCTAssertTrue(app.staticTexts["最近一次 37.5 kg"].waitForExistence(timeout: 10))
        attachPreview("动作负重趋势", in: app)

        historyBar.buttons.firstMatch.tap()
        let repeatWorkout = app.buttons["report.repeatWorkout"]
        for _ in 0..<4 where !repeatWorkout.isHittable { app.swipeUp() }
        XCTAssertTrue(repeatWorkout.isHittable)
        repeatWorkout.tap()
        XCTAssertTrue(app.navigationBars["训练中"].waitForExistence(timeout: 10))
        XCTAssertTrue(weight.waitForExistence(timeout: 10))
        XCTAssertEqual(weight.value as? String, "37.5")
        XCTAssertFalse(app.staticTexts["已完成 1 组"].exists)
        XCTAssertFalse(finish.isEnabled)
        attachPreview("按历史记录再练", in: app)
    }
    @MainActor
    func testGeneratedWeekCanBeAdoptedAndSurvivesRelaunch() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FITNESS_UI_TEST_ID"] = UUID().uuidString
        app.launch()
        skipWelcome(in: app)
        app.tabBars.buttons["训练"].tap()
        app.buttons["training.generate"].tap()
        let preview = app.buttons["training.preview"]
        if !preview.isHittable { app.swipeUp() }
        preview.tap()
        let adopt = app.buttons["training.adopt"]
        XCTAssertTrue(adopt.waitForExistence(timeout: 10))
        let view = XCTAttachment(screenshot: app.screenshot())
        view.name = "推荐训练周"
        view.lifetime = .keepAlways
        add(view)
        for _ in 0..<10 {
            if adopt.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(adopt.isHittable)
        adopt.tap()
        XCTAssertTrue(app.staticTexts["全身训练"].firstMatch.waitForExistence(timeout: 10))
        // The updated training week can appear underneath the dismissing recommendation sheet.
        XCTAssertTrue(adopt.waitForNonExistence(timeout: 15))
        let edit = app.buttons["编辑训练计划"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: edit)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 15), .completed)
        edit.tap()
        XCTAssertTrue(app.navigationBars["编辑训练计划"].waitForExistence(timeout: 15))
        let monday = app.buttons["plan.adjust.一"]
        XCTAssertTrue(monday.waitForExistence(timeout: 10))
        monday.tap()
        app.buttons["移到周二"].tap()
        let save = app.buttons["保存计划"]
        for _ in 0..<8 where !save.isHittable { app.swipeUp() }
        save.tap()
        XCTAssertTrue(app.staticTexts["周二"].waitForExistence(timeout: 10))
        app.terminate()
        app.launch()
        let training = app.tabBars.buttons["训练"]
        XCTAssertTrue(training.waitForExistence(timeout: 15))
        training.tap()
        XCTAssertTrue(app.staticTexts["全身训练"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["周二"].exists)
        XCTAssertFalse(app.staticTexts["周一"].exists)
    }

    @MainActor
    private func skipWelcome(in app: XCUIApplication, capture: Bool = false) {
        let skip = app.buttons["先逛逛"]
        XCTAssertTrue(skip.waitForExistence(timeout: 20))
        waitForVisibleAction(skip)
        let scroll = app.scrollViews.firstMatch
        XCTAssertTrue(scroll.waitForExistence(timeout: 10))
        XCTAssertLessThanOrEqual(skip.frame.maxY, scroll.frame.minY + 1,
                                 "先逛逛的点击区域需要在滚动视图之外")
        if capture { attachPreview("第一次打开", in: app) }
        skip.tap()
        // First rendering of a tab hierarchy on the hosted simulator can
        // block accessibility queries. Verify both sides of the transition.
        XCTAssertTrue(app.tabBars.buttons["今天"].waitForExistence(timeout: 25))
        XCTAssertTrue(skip.waitForNonExistence(timeout: 10))
    }

    @MainActor
    private func waitForVisibleAction(_ element: XCUIElement, timeout: TimeInterval = 30,
                                      file: StaticString = #filePath, line: UInt = #line) {
        let ready = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND hittable == true AND enabled == true"), object: element
        )
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: timeout), .completed,
                       "等待控件可点击超时 · \(element)", file: file, line: line)
    }

    @MainActor
    private func checkCameraControls(in app: XCUIApplication) {
        let record = app.buttons["capture.record"]
        let preview = app.staticTexts["capture.mockPreview"]
        XCTAssertTrue(record.waitForExistence(timeout: 10))
        XCTAssertTrue(preview.waitForExistence(timeout: 10))
        // The simulator has no live alignment samples. Do not enable capture
        // just to check the position of the record button.
        XCTAssertFalse(record.isEnabled)
        let screen = app.frame
        let action = record.frame
        let center = preview.frame
        let placement = app.staticTexts["capture.placement"]
        XCTAssertTrue(placement.waitForExistence(timeout: 10))
        let guide = placement.frame
        XCTAssertTrue(screen.contains(action))
        XCTAssertTrue(screen.contains(center))
        XCTAssertTrue(screen.contains(guide))
        XCTAssertLessThan(center.maxY, guide.minY)
        // Leave the status row above the pinned button unobstructed.
        XCTAssertLessThanOrEqual(guide.maxY + 32, action.minY)
        XCTAssertGreaterThanOrEqual(action.height, 44)
        XCTAssertFalse(app.buttons["capture.stop"].exists)
    }

    private func attachPreview(_ title: String, in app: XCUIApplication) {
        let preview = XCTAttachment(screenshot: app.screenshot())
        preview.name = title
        preview.lifetime = .keepAlways
        add(preview)
    }
}
