import XCTest
@testable import Fitness

final class CameraRecordingGateTests: XCTestCase {
    private let first = URL(fileURLWithPath: "/clips/\(UUID().uuidString).mov")
    private let next = URL(fileURLWithPath: "/clips/\(UUID().uuidString).mov")

    func testNormalStopAndFinishAreEachConsumedOnce() {
        var gate = CameraRecordingGate()
        XCTAssertTrue(gate.begin(first))
        XCTAssertFalse(gate.didStart(first))
        XCTAssertTrue(gate.requestStop(first))
        XCTAssertFalse(gate.requestStop(first))
        XCTAssertEqual(gate.takeFinished(first), first)
        XCTAssertNil(gate.file)
        XCTAssertNil(gate.takeFinished(first))
        XCTAssertFalse(gate.requestStop(first))
    }

    func testImmediateStopIsSentOnlyWhenRecordingStarts() {
        var gate = CameraRecordingGate()
        XCTAssertTrue(gate.begin(first))
        XCTAssertFalse(gate.requestStop(first))
        XCTAssertFalse(gate.requestStop(first))
        XCTAssertTrue(gate.didStart(first))
        XCTAssertFalse(gate.didStart(first))
        XCTAssertFalse(gate.requestStop(first))
        XCTAssertEqual(gate.takeFinished(first), first)
    }

    func testFinishBeforeStartReleasesReservationAndClearsDeferredStop() {
        var gate = CameraRecordingGate()
        XCTAssertTrue(gate.begin(first))
        XCTAssertFalse(gate.requestStop(first))
        XCTAssertEqual(gate.takeFinished(first), first)
        XCTAssertFalse(gate.didStart(first))
        XCTAssertTrue(gate.begin(next))
        XCTAssertFalse(gate.didStart(next))
        XCTAssertTrue(gate.requestStop(next))
        XCTAssertEqual(gate.takeFinished(next), next)
    }

    func testSameFilenameInAnotherDirectoryCannotControlRecording() {
        var gate = CameraRecordingGate()
        let other = URL(fileURLWithPath: "/unrelated").appendingPathComponent(first.lastPathComponent)
        XCTAssertTrue(gate.begin(first))
        XCTAssertFalse(gate.didStart(other))
        XCTAssertFalse(gate.requestStop(first))
        XCTAssertFalse(gate.didStart(other))
        XCTAssertNil(gate.takeFinished(other))
        XCTAssertEqual(gate.file, first)
        XCTAssertTrue(gate.didStart(first))
        XCTAssertEqual(gate.takeFinished(first), first)
    }

    func testReentryAndLateCallbacksCannotReplaceOrStopAnotherRecording() {
        var gate = CameraRecordingGate()
        XCTAssertTrue(gate.begin(first))
        XCTAssertFalse(gate.begin(first))
        XCTAssertFalse(gate.begin(next))
        XCTAssertEqual(gate.takeFinished(first), first)
        XCTAssertTrue(gate.begin(next))
        XCTAssertFalse(gate.requestStop(first))
        XCTAssertFalse(gate.didStart(first))
        XCTAssertNil(gate.takeFinished(first))
        XCTAssertEqual(gate.file, next)
        XCTAssertFalse(gate.didStart(next))
        XCTAssertFalse(gate.requestStop(first))
        XCTAssertTrue(gate.requestStop(next))
        XCTAssertEqual(gate.takeFinished(next), next)
    }
}
