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

extension CameraRecordingGateTests {
    private var subject: CGRect { CGRect(x: 0.36, y: 0.4, width: 0.21, height: 0.32) }
    private func makeShutter() -> TripodShutter {
        TripodShutter(scope: .init(workout: UUID(), photo: UUID(), framing: UUID(), movement: "深蹲"),
                      anchor: subject, tapped: 20)
    }

    func testTripodRequiresThreeNewSoloFramesAndConsumesConsentOnce() {
        var gate = makeShutter()
        let scope = gate.scope
        for t in [20.1, 21, 24.95, 25.2, 25.4] {
            XCTAssertEqual(gate.observe(.wearer(subject), current: scope, requested: t, now: t + 0.1), .wait)
        }
        XCTAssertEqual(gate.observe(.wearer(subject), current: scope, requested: 25.6, now: 25.7), .start)
        XCTAssertEqual(gate.observe(.wearer(subject), current: scope, requested: 26, now: 26.1), .cancel)
    }

    func testTripodRejectsCrowdsExpiryAndAnyChangeOfScope() {
        for i in 0...7 {
            var gate = makeShutter()
            let s = gate.scope
            let current = TripodShutter.Scope(workout: i == 0 ? UUID() : s.workout,
                photo: i == 1 ? UUID() : s.photo, framing: i == 2 ? UUID() : s.framing,
                movement: i == 3 ? "卧推" : s.movement)
            let t: Double = i == 4 ? 28.5 : (i == 5 ? 19 : 22)
            XCTAssertEqual(gate.observe(i == 6 ? .ambiguous : .wearer(subject), current: i == 7 ? nil : current,
                                        requested: t, now: t), .cancel)
            XCTAssertFalse(gate.active(s, now: 26))
        }
    }

    func testTripodRestartsEvidenceAfterLossDriftDuplicatesAndLateResults() {
        for i in 0...6 {
            var gate = makeShutter()
            let s = gate.scope
            for t in [25.0, 25.2] {
                XCTAssertEqual(gate.observe(.wearer(subject), current: s, requested: t, now: t + 0.03), .wait)
            }
            let result: TripodShutter.Observation
            switch i {
            case 0: result = .empty
            case 1: result = .wearer(subject.offsetBy(dx: 0.12, dy: 0))
            case 2: result = .wearer(subject.insetBy(dx: 0.07, dy: 0.11))
            case 3: result = .wearer(.null)
            default: result = .wearer(subject)
            }
            let t = i == 4 ? 25.2 : (i == 5 ? 26.1 : 25.4)
            XCTAssertEqual(gate.observe(result, current: s, requested: t, now: t + (i == 6 ? 0.65 : 0.05)), .wait)
            XCTAssertEqual(gate.observe(.wearer(subject), current: s, requested: 26.3, now: 26.4), .wait)
        }
    }
}
