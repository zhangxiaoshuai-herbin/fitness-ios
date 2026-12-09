import XCTest

final class TrainingFlowTests: XCTestCase {
    @MainActor
    func testRecordedSetSurvivesTerminationAndCanFinishFromToday() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FITNESS_UI_TEST_ID"] = UUID().uuidString
        app.launch()
        XCTAssertTrue(app.buttons["先逛逛"].waitForExistence(timeout: 15))
        app.buttons["先逛逛"].tap()
        app.tabBars.buttons["训练"].tap()
        app.buttons["training.openWorkout"].tap()
        let name = app.textFields["动作名称"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Squat\n")
        app.buttons["记录一组"].tap()
        XCTAssertTrue(app.staticTexts["已完成 1 组"].exists)
        app.terminate()
        app.launch()
        let resume = app.buttons["workout.resume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 15))
        resume.tap()
        XCTAssertTrue(app.staticTexts["已完成 1 组"].waitForExistence(timeout: 10))
        let finish = app.buttons["结束并查看报告"]
        for _ in 0..<4 {
            if finish.isHittable { break }
            app.swipeUp()
        }
        finish.tap()
        XCTAssertTrue(app.navigationBars["训练报告"].waitForExistence(timeout: 10))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["我的"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["workout.resume"].exists)
    }
    @MainActor
    func testGeneratedWeekCanBeAdoptedAndSurvivesRelaunch() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FITNESS_UI_TEST_ID"] = UUID().uuidString
        app.launch()
        let skip = app.buttons["先逛逛"]
        XCTAssertTrue(skip.waitForExistence(timeout: 15))
        skip.tap()
        app.tabBars.buttons["训练"].tap()
        app.buttons["training.generate"].tap()
        app.buttons["training.preview"].tap()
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
        app.terminate()
        app.launch()
        let training = app.tabBars.buttons["训练"]
        XCTAssertTrue(training.waitForExistence(timeout: 15))
        training.tap()
        XCTAssertTrue(app.staticTexts["全身训练"].firstMatch.waitForExistence(timeout: 10))
    }
}
