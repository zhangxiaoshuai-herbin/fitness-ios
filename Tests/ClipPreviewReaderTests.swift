import CoreGraphics
import Vision
import XCTest
@testable import Fitness

final class ClipPreviewReaderTests: XCTestCase {
    private func movie() throws -> URL {
        try XCTUnwrap(Bundle(for: Self.self).url(forResource: "squat-observed", withExtension: "mp4"))
    }

    func testRangeAndBothStillsAreAvailableWithoutPoseDetection() async throws {
        let url = try movie()
        let reader = ClipPreviewReader(url: url, station: GymStation.rack.rawValue)
        let duration = try await reader.duration()
        XCTAssertEqual(duration, 10, accuracy: 0.1)

        let first = try await reader.decode(at: 0)
        XCTAssertTrue(first.people.isEmpty)
        XCTAssertEqual(first.time, 0, accuracy: 0.081)
        XCTAssertGreaterThan(first.image.width, 0)
        XCTAssertGreaterThan(first.image.height, 0)
        XCTAssertLessThanOrEqual(max(first.image.width, first.image.height), 720)
        let moved = try await ClipPreviewReader(url: url, station: GymStation.rack.rawValue).decode(at: 0.5)
        XCTAssertTrue((0.499...0.581).contains(moved.time))
        XCTAssertTrue(moved.people.isEmpty)
        for cutoff in [4.5, duration] {
            let end = try await ClipPreviewReader.endImage(url: url, cutoff: cutoff)
            XCTAssertEqual(end.width, first.image.width)
            XCTAssertEqual(end.height, first.image.height)
        }
    }

    func testMissingMovieAndInvalidTimesAreRejected() async throws {
        let url = try movie()
        let missing = ClipPreviewReader(url: url.appendingPathExtension("missing"), station: GymStation.rack.rawValue)
        do {
            _ = try await missing.duration()
            XCTFail("缺失的录像不能提供有效时长")
        } catch { }
        let reader = ClipPreviewReader(url: url, station: GymStation.rack.rawValue)
        for time in [-1.0, .nan, .infinity] {
            do {
                _ = try await reader.decode(at: time)
                XCTFail("不能解码无效的起点")
            } catch CocoaError.fileReadCorruptFile { }
            do {
                _ = try await ClipPreviewReader.endImage(url: url, cutoff: time)
                XCTFail("不能解码无效的终点")
            } catch CocoaError.fileReadCorruptFile { }
        }
    }

    func testCancelledIdentificationKeepsTheDecodedStill() async throws {
        let reader = ClipPreviewReader(url: try movie(), station: GymStation.rack.rawValue)
        let still = try await reader.decode(at: 0)
        let task = Task {
            // Cancel inside the task to avoid racing the availability of the Vision model.
            withUnsafeCurrentTask { $0?.cancel() }
            return try await reader.identify(still)
        }
        do {
            _ = try await task.value
            XCTFail("过期请求不应提交识别结果")
        } catch is CancellationError { }
        XCTAssertTrue(still.people.isEmpty)
        XCTAssertGreaterThan(still.image.width, 0)
    }

    func testSelectionRequiresDistinctPersonAndVisibleJointsExceptOnBench() async throws {
        let url = try movie()
        let rack = ClipPreviewReader(url: url, station: GymStation.rack.rawValue)
        let bench = ClipPreviewReader(url: url, station: GymStation.bench.rawValue)
        let still = try await rack.decode(at: 0)
        let torso = TorsoLocation(center: CGPoint(x: 0.4, y: 0.6), span: 0.2)
        let box = CGRect(x: 0.3, y: 0.45, width: 0.2, height: 0.3)
        let hidden = PosePerson(joints: [:], torso: torso, box: box)
        let visible = PosePerson(joints: [
            .rightHip: .init(location: CGPoint(x: 0.4, y: 0.5), confidence: 0.9),
            .rightKnee: .init(location: CGPoint(x: 0.45, y: 0.3), confidence: 0.9),
            .rightAnkle: .init(location: CGPoint(x: 0.4, y: 0.1), confidence: 0.9)
        ], torso: torso, box: box)
        let hiddenFrame = PoseFrame(image: still.image, people: [hidden], time: still.time)
        let visibleFrame = PoseFrame(image: still.image, people: [visible], time: still.time)
        let crowded = PoseFrame(image: still.image, people: [hidden, visible], time: still.time)
        let cases: [(ClipPreviewReader, PoseFrame, Int, Bool)] = [
            (bench, still, 0, false), (bench, hiddenFrame, -1, false), (rack, visibleFrame, 1, false),
            (bench, crowded, 0, false), (rack, crowded, 1, false),
            (bench, hiddenFrame, 0, true), (rack, hiddenFrame, 0, false), (rack, visibleFrame, 0, true)
        ]
        for (reader, frame, index, expected) in cases {
            let allowed = await reader.canStart(frame, index: index)
            XCTAssertEqual(allowed, expected)
        }
    }
}
