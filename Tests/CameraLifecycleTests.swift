import XCTest
@testable import Fitness

final class CameraLifecycleTests: XCTestCase {
    private func background(shift: Int = 0, light: Int = 0, subject: Bool = false,
                            height: Int = 360, covered: Bool = false) -> TripodEdges? {
        let stride = 208
        var pixels = [UInt8](repeating: 0, count: height * stride)
        for y in 0..<height {
            for x in 0..<200 {
                let column = x + shift
                let value = (column * 27 + y * 31 + column * y / 3) % 160
                let blank = (subject && x > 48 && x < 152) || (covered && x < 48 && y < 120)
                pixels[y * stride + x] = blank ? 50 : UInt8(value + 32 + light)
            }
        }
        return pixels.withUnsafeBufferPointer {
            TripodEdges(luma: $0, width: 200, height: height, stride: stride)
        }
    }

    private func checkedFrame() throws -> FullBodyFraming.Reference {
        var first = FullBodyFraming()
        first.sample(try XCTUnwrap(background()), at: 1)
        first.confirm(true, now: 1.2)
        return try XCTUnwrap(first.reference(now: 1.5))
    }

    func testFullBodyReturnRequiresTwoNewShotsWithMatchingBackground() throws {
        var second = FullBodyFraming(repeating: try checkedFrame())
        let fresh = try XCTUnwrap(background(light: 12, subject: true))
        second.sample(fresh, at: 98)
        second.sample(fresh, at: 98)
        XCTAssertFalse(second.confirmed)
        second.sample(fresh, at: 98.25)
        XCTAssertTrue(second.reused)
        XCTAssertTrue(second.confirmed)
        XCTAssertNotNil(second.reference(now: 98.5))
        XCTAssertNil(second.reference(now: 99.25))
        second.sample(background(shift: 5), at: 98.6)
        XCTAssertFalse(second.confirmed)
        second.sample(fresh, at: 98.9)
        XCTAssertFalse(second.confirmed)
    }

    func testFullBodyCannotReplayAfterMovingCoveringOrResizing() throws {
        let saved = try checkedFrame()
        let fresh = try XCTUnwrap(background())
        for other in [background(shift: 4), background(height: 370), background(covered: true), nil] {
            var check = FullBodyFraming(repeating: saved)
            check.sample(fresh, at: 6)
            check.sample(other, at: 6.25)
            check.sample(fresh, at: 6.5)
            check.sample(fresh, at: 6.75)
            XCTAssertFalse(check.confirmed)
            XCTAssertNil(check.reference(now: 7))
        }
    }

    func testFullBodyRepeatExpiresAndHonorsManualCancellation() throws {
        let saved = try checkedFrame()
        let fresh = try XCTUnwrap(background())
        for (first, last) in [(301.4, 301.7), (4.0, 5.0), (0.0, 0.25)] {
            var check = FullBodyFraming(repeating: saved)
            check.sample(fresh, at: first)
            check.sample(fresh, at: last)
            XCTAssertFalse(check.confirmed)
        }
        var check = FullBodyFraming(repeating: saved)
        check.sample(fresh, at: 10)
        check.confirm(false, now: 10.1)
        check.sample(fresh, at: 10.25)
        check.sample(fresh, at: 10.5)
        XCTAssertFalse(check.confirmed)
    }

    func testBlankOrTruncatedFrameNeverAuthorizesAnotherSet() {
        let blank = [UInt8](repeating: 128, count: 200 * 360)
        blank.withUnsafeBufferPointer {
            XCTAssertNil(TripodEdges(luma: $0, width: 200, height: 360, stride: 200))
            XCTAssertNil(TripodEdges(luma: $0, width: 200, height: 360, stride: 201))
            XCTAssertNil(TripodEdges(luma: $0, width: 200, height: 360, stride: 0))
        }
        var check = FullBodyFraming()
        check.sample(nil, at: 20)
        check.confirm(true, now: 20.2)
        XCTAssertTrue(check.confirmed)
        XCTAssertNil(check.reference(now: 20.2))
        check.sample(nil, at: 21.2)
        XCTAssertFalse(check.confirmed)
    }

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
