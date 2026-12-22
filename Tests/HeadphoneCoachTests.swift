import AVFoundation
import XCTest
@testable import Fitness

final class HeadphoneCoachTests: XCTestCase {
    func testNoSpeakerOrUnidentifiedDevice() {
        for port: AVAudioSession.Port in [.builtInSpeaker, .airPlay, .builtInReceiver, .carAudio, .usbAudio] {
            XCTAssertNil(CoachOutput(kind: port, uid: "A", name: "Pods", count: 1))
        }
        XCTAssertNil(CoachOutput(kind: .headphones, uid: "", name: "Pods", count: 1))
        XCTAssertNil(CoachOutput(kind: .bluetoothA2DP, uid: "A", name: " ", count: 1))
        XCTAssertNil(CoachOutput(kind: .headphones, uid: "A", name: "Wired", count: 2))
    }

    func testBluetoothNeedsConfirmationEvenWithSameName() throws {
        let wired = try XCTUnwrap(CoachOutput(kind: .headphones, uid: "A", name: "Pods", count: 1))
        XCTAssertFalse(wired.bluetooth)
        for port: AVAudioSession.Port in [.bluetoothA2DP, .bluetoothHFP, .bluetoothLE] {
            let bt = try XCTUnwrap(CoachOutput(kind: port, uid: "A", name: "Pods", count: 1))
            XCTAssertTrue(bt.bluetooth)
            XCTAssertNotEqual(bt, wired)
            XCTAssertNotEqual(bt, CoachOutput(kind: port, uid: "B", name: "Pods", count: 1))
        }
    }
}
