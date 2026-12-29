import XCTest
@testable import Fitness

final class CameraRecordingGateTests: XCTestCase {
    private let first = URL(fileURLWithPath: "/clips/\(UUID().uuidString).mov")
    private let next = URL(fileURLWithPath: "/clips/\(UUID().uuidString).mov")

    func testRecordingClockStartsAtFileCallbackAndCapsAtOutputLimit() {
        let take = CaptureClock(startedAt: 450.75)
        XCTAssertEqual(take.elapsed(at: 449), 0)
        XCTAssertEqual(take.elapsed(at: 451.74), 0)
        XCTAssertEqual(CaptureClock.label(take.elapsed(at: 451.75)), "00:01")
        XCTAssertEqual(CaptureClock.label(take.elapsed(at: 510.75)), "01:00")
        XCTAssertEqual(CaptureClock.label(take.elapsed(at: 629.9)), "02:59")
        XCTAssertEqual(CaptureClock.label(take.elapsed(at: 655)), "03:00")
        let nextTake = CaptureClock(startedAt: 670)
        XCTAssertEqual(CaptureClock.label(nextTake.elapsed(at: 670)), "00:00")
    }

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
