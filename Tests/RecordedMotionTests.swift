import AVFoundation
import XCTest
#if os(iOS)
@testable import Fitness
#endif

final class RecordedMotionTests: XCTestCase {
    func testBarbellSquatAgainstThreeObservedCycles() async throws {
        try await check("squat-observed", station: .rack, target: CGPoint(x: 0.55, y: 0.57),
                        completionWindows: [2.75...3.75, 5.75...6.75, 8.75...9.75])
    }

    func testBarbellBenchAgainstTwoObservedCycles() async throws {
        try await check("bench-observed", station: .bench, target: CGPoint(x: 0.53, y: 0.45),
                        completionWindows: [2.15...3.45, 5.5...6.9])
    }

    private func check(_ name: String, station: GymStation, target: CGPoint,
                       completionWindows: [ClosedRange<Double>]) async throws {
        let url = try XCTUnwrap(Bundle(for: RecordedMotionTests.self).url(forResource: name, withExtension: "mp4"))
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        let reader = ClipPoseReader(asset: asset, station: station.rawValue)
        let seed: PoseFrame
        do {
            seed = try await reader.frame(0)
        } catch {
            #if targetEnvironment(simulator)
            let issue = error as NSError
            if issue.domain == "com.apple.Vision", issue.code == 9,
               issue.localizedDescription.contains("Unable to setup request in VNDetectHumanBodyPoseRequest") {
                throw XCTSkip("模拟器无法初始化人体姿态模型，本构建另在原生 macOS 执行同一录像断言。")
            }
            #endif
            throw error
        }
        // This is the subject selected by a tap, not an automatic choice of
        // whoever moves most. The coordinates refer to the stored crop.
        let choices = seed.people.indices.map { i in
            (index: i, distance: hypot(seed.people[i].torso.center.x - target.x, seed.people[i].torso.center.y - target.y))
        }.sorted { $0.distance < $1.distance }
        let chosen = try XCTUnwrap(choices.first, "Vision 没有在起始画面检测到训练者")
        XCTAssertLessThan(chosen.distance, 0.24, "检测到的人偏离人工标注的训练者")
        let review = try await reader.analyze(seed: seed, index: chosen.index, duration: duration) { _ in }
        let encoded = try JSONEncoder().encode(review)
        let attachment = XCTAttachment(data: encoded, uniformTypeIdentifier: "public.json")
        attachment.name = name + "-review.json"
        attachment.lifetime = .keepAlways
        add(attachment)
        print("FITNESS_RECORDED_MOTION \(name) expected=\(completionWindows.count) \(String(decoding: encoded, as: UTF8.self))")
        XCTAssertTrue(review.hasUsableCoverage)
        XCTAssertFalse(review.interrupted)
        XCTAssertEqual(review.completions.count, completionWindows.count)
        for (time, window) in zip(review.completions, completionWindows) {
            XCTAssertTrue(window.contains(time), "回位时间 \(time) 不在人工核对区间 \(window)")
        }
    }
}
