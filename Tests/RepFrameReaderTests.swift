import CoreGraphics
import Foundation
import XCTest
#if os(iOS)
@testable import Fitness
#endif

final class RepFrameReaderTests: XCTestCase {
    private func sampleURL() throws -> URL {
        try XCTUnwrap(Bundle(for: Self.self).url(forResource: "squat-observed", withExtension: "mp4"))
    }

    private func comparison(bendOffset: Double = 0, lastEnd: Double = 9.249333) throws -> RepComparison {
        let joints = [CGPoint(x: 0.61, y: 0.74), CGPoint(x: 0.50, y: 0.74), CGPoint(x: 0.56, y: 0.94)]
        let cycles = [
            ObservedCycle(start: 1.124333, bent: 1.499333, end: 3.249333, bendFrame:
                BendFrame(time: 2.249333, angle: 61, points: joints, requestedTime: 2.291)),
            ObservedCycle(start: 7.499333, bent: 7.874333, end: lastEnd, bendFrame:
                BendFrame(time: 8.249333 + bendOffset, angle: 59, points: joints, requestedTime: 8.291))
        ]
        let review = MotionReview(start: 0.041, end: max(9.874333, lastEnd), completions: cycles.map(\.end),
                                  visibleSamples: 80, samples: 80, interrupted: false, cycles: cycles)
        return try XCTUnwrap(RepComparison(review: review, confirmed: 2))
    }

    func testScrubbingStaysInsideEachRecordedCycle() async throws {
        let url = try sampleURL(), selection = try comparison()
        let reader = RepFrameReader()
        for fraction in [0.0, 0.25, 0.5, 0.95, 1.0, 0.1] {
            let pair = try await reader.read(selection, from: url, at: .progress(fraction))
            for (entry, still) in [(selection.first, pair.first), (selection.second, pair.second)] {
                XCTAssertNil(still.bend)
                XCTAssertTrue((entry.cycle.start...entry.cycle.end).contains(still.time))
                XCTAssertEqual(still.time, entry.time(at: fraction), accuracy: 0.09)
                XCTAssertGreaterThan(still.image.width, 0)
                XCTAssertLessThanOrEqual(max(still.image.width, still.image.height), 800)
            }
            print("FITNESS_COMPARE \(fraction) actual=\(pair.first.time),\(pair.second.time)")
        }
    }

    func testOnlyExactFramePairCanCarryJointLines() async throws {
        let url = try sampleURL(), reader = RepFrameReader()
        let pair = try await reader.read(try comparison(), from: url, at: .bends)
        XCTAssertEqual(pair.first.bend?.angle, 61)
        XCTAssertEqual(pair.second.bend?.angle, 59)
        do {
            _ = try await reader.read(try comparison(bendOffset: 0.017), from: url, at: .bends)
            XCTFail("A non-existent second frame must invalidate the whole pair")
        } catch is CocoaError {}
    }

    func testBadPositionAndPastEndCannotReturnAnOldPair() async throws {
        let url = try sampleURL(), reader = RepFrameReader(), selection = try comparison()
        _ = try await reader.read(selection, from: url, at: .progress(0.4))
        for invalid in [Double.nan, .infinity, -0.01, 1.01] {
            do {
                _ = try await reader.read(selection, from: url, at: .progress(invalid))
                XCTFail("Invalid progress \(invalid)")
            } catch is CocoaError {}
        }
        do {
            _ = try await reader.read(try comparison(lastEnd: 60), from: url, at: .progress(0.1))
            XCTFail("An incomplete file cannot support a comparison")
        } catch is CocoaError {}
        let missing = url.deletingLastPathComponent().appendingPathComponent("not-present.mp4")
        do {
            _ = try await reader.read(selection, from: missing, at: .bends)
            XCTFail("The cached asset must not replace a missing clip")
        } catch {}
    }
}
