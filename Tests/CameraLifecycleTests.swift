import XCTest
@testable import Fitness

final class CameraLifecycleTests: XCTestCase {
    func testReopeningCannotReuseAnEarlierPermissionOrPreviewResult() {
        var life = CameraLifecycle()
        let first = life.open()
        life.close()
        XCTAssertFalse(life.accepts(first))
        let next = life.open()
        XCTAssertFalse(life.accepts(first))
        XCTAssertTrue(life.accepts(next))
        XCTAssertNotEqual(first, next)
    }

    func testSavingKeepsTheLatestInterruptionOrClosure() {
        var life = CameraLifecycle()
        let request = life.open()
        life.interrupt(needsRestart: true)
        life.interrupt(needsRestart: false)
        XCTAssertFalse(life.accepts(request))
        XCTAssertEqual(life.intent, .needsRestart)
        life.close()
        life.interrupt(needsRestart: true)
        XCTAssertEqual(life.intent, .closed)
        life.open()
        life.interrupt(needsRestart: false)
        XCTAssertEqual(life.intent, .interrupted)
        let resumed = life.open()
        XCTAssertTrue(life.accepts(resumed))
    }

    func testSwitchingBackToTheSameStationRejectsBothOlderSamples() {
        var outline = CameraSampleWindow()
        let rack = outline.reset()
        XCTAssertTrue(outline.accept(rack, sampledAt: 10, now: 10.1))
        let bench = outline.reset()
        let rackAgain = outline.reset()
        XCTAssertFalse(outline.accept(rack, sampledAt: 10.2, now: 10.3))
        XCTAssertFalse(outline.accept(bench, sampledAt: 10.25, now: 10.3))
        XCTAssertFalse(outline.fresh(at: 10.3))
        XCTAssertTrue(outline.accept(rackAgain, sampledAt: 10.3, now: 10.4))
        XCTAssertTrue(outline.fresh(at: 10.5))
    }

    func testSampleAgeStartsAtCaptureAndOldFramesCannotExtendIt() {
        var tilt = CameraSampleWindow()
        let token = tilt.reset()
        XCTAssertFalse(tilt.accept(token, sampledAt: .nan, now: 30))
        XCTAssertFalse(tilt.accept(token, sampledAt: 31, now: 30))
        XCTAssertFalse(tilt.accept(token, sampledAt: 29, now: 30))
        XCTAssertTrue(tilt.accept(token, sampledAt: 30, now: 30.8))
        XCTAssertFalse(tilt.accept(token, sampledAt: 29.99, now: 30.9))
        XCTAssertTrue(tilt.fresh(at: 30.99))
        XCTAssertFalse(tilt.fresh(at: 31))
        tilt.reset()
        XCTAssertFalse(tilt.accept(token, sampledAt: 31.1, now: 31.2))
    }
}
