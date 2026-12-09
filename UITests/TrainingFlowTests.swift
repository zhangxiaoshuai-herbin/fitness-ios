import XCTest

final class TrainingFlowTests: XCTestCase {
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
