import AVFoundation
import XCTest
@testable import Fitness

final class RepTempoTests: XCTestCase {
    private func report() -> MotionReview {
        let cycles = [ObservedCycle(start: 1, bent: 1.5, end: 2.5),
                      ObservedCycle(start: 5, bent: 5.5, end: 7),
                      ObservedCycle(start: 8, bent: 8.5, end: 9.75)]
        return MotionReview(start: 0, end: 10, completions: cycles.map(\.end), visibleSamples: 80,
                            samples: 80, interrupted: false, cycles: cycles)
    }

    func testTimingExcludesGapsAndHandlesTiesAndPartialSelection() throws {
        var motion = report()
        let tempo = try XCTUnwrap(motion.comparableTempo(confirmed: 3))
        XCTAssertEqual(tempo.durations, [1.5, 2, 1.75])
        XCTAssertEqual(tempo.median, 1.75)
        XCTAssertEqual(tempo.shortestIndex, 0)
        XCTAssertEqual(tempo.longestIndex, 1)
        XCTAssertEqual(tempo.difference, .uncertain)
        XCTAssertFalse(tempo.showsContrast)
        XCTAssertEqual(tempo.meanReturnInterval, 3.625)
        XCTAssertTrue(tempo.summary.contains("含中间休息"))
        XCTAssertFalse(tempo.summary.contains("多用"))
        motion.requestedEnd = 10.125
        XCTAssertTrue(motion.needsCountCheck)
        XCTAssertNotNil(motion.comparableTempo(confirmed: 3))
        motion.cycles?[0] = ObservedCycle(start: 0.5, bent: 1.5, end: 2.5)
        let tied = try XCTUnwrap(motion.comparableTempo(confirmed: nil))
        XCTAssertFalse(tied.showsContrast)
        XCTAssertEqual(tied.longestIndex, 0)
        XCTAssertEqual(tied.shortestIndex, 2)
    }

    func testWholeSampleAndRelativeMarginsApplyInBothDirections() {
        XCTAssertEqual(ClipFrameBatch.interval, 0.125)
        for swap in [false, true] {
            func verdict(_ a: Double, _ b: Double) -> RepTempo.Difference {
                swap ? RepTempo.difference(b, a) : RepTempo.difference(a, b)
            }
            XCTAssertEqual(verdict(1, 1.199), .close)
            XCTAssertEqual(verdict(1, 1.2), .uncertain)
            XCTAssertEqual(verdict(1, 1.699), .uncertain)
            XCTAssertEqual(verdict(1, 1.7), .clear)
            XCTAssertEqual(verdict(4, 4.7), .close)
            XCTAssertEqual(verdict(4, 4.75), .uncertain)
            XCTAssertEqual(verdict(4, 5.28), .uncertain)
            XCTAssertEqual(verdict(4, 5.28125), .clear)
        }
    }

    func testNoComparisonForAmbiguousIncompleteOrInvalidTiming() {
        var motion = report()
        XCTAssertNil(motion.comparableTempo(confirmed: 4))
        motion.unconfirmedBendTime = 3
        XCTAssertNil(motion.comparableTempo(confirmed: nil))
        motion = report()
        motion.longestJointGap = 0.5
        XCTAssertNil(motion.comparableTempo(confirmed: 3))
        motion = report()
        motion.stopReason = .weakTrack
        XCTAssertNil(motion.comparableTempo(confirmed: 3))
        motion = report()
        motion.cycles?.removeLast()
        XCTAssertNil(motion.tempo)
        motion = report()
        motion.cycles?[0].end = 2.6
        XCTAssertNil(motion.tempo)
        motion = report()
        motion.cycles?[1] = ObservedCycle(start: 2.25, bent: 4, end: 7)
        XCTAssertNil(motion.tempo)
        motion = report()
        motion.cycles?[1] = ObservedCycle(start: 5, bent: .nan, end: 7)
        XCTAssertNil(motion.tempo)
        motion = report()
        motion.cycles = nil
        XCTAssertNil(motion.tempo)
    }

    @MainActor
    func testDeadlineAlsoCoversAStalledFirstRead() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "squat-observed", withExtension: "mp4"))
        let playback = RepPlayback(timeout: .milliseconds(200)) {
            try await Task.sleep(for: .seconds(20))
        }
        let clock = ContinuousClock()
        let started = clock.now
        await playback.load(url: url, window: 1.125...3.25, speed: 1, autoplay: true)
        XCTAssertLessThan(started.duration(to: clock.now), .seconds(5))
        XCTAssertTrue(playback.failed)
        XCTAssertFalse(playback.ready)
        XCTAssertFalse(playback.playing)
        XCTAssertNil(playback.loop)
        XCTAssertNil(playback.player.currentItem)
        playback.clear()
        XCTAssertFalse(playback.failed)
    }

    @MainActor
    func testLateFirstReadCannotReplaceAnotherRepetition() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "squat-observed", withExtension: "mp4"))
        var suspended: CheckedContinuation<Void, Never>?
        var first = true
        let playback = RepPlayback {
            if first {
                first = false
                await withCheckedContinuation { suspended = $0 }
            }
        }
        defer { suspended?.resume(); playback.clear() }
        let pending = Task { @MainActor in
            await playback.load(url: url, window: 1.125...3.25, speed: 1, autoplay: true)
        }
        for _ in 0..<100 {
            if suspended != nil { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertNotNil(suspended)
        let second = 4.375...6.375
        await playback.load(url: url, window: second, speed: 1, autoplay: false)
        let active = try XCTUnwrap(playback.loop)
        suspended?.resume()
        suspended = nil
        await pending.value
        await Task.yield()
        XCTAssertTrue(playback.loop === active)
        XCTAssertTrue(playback.ready)
        XCTAssertFalse(playback.failed)
        XCTAssertFalse(playback.playing)
        playback.play(speed: 1)
        try await assertLoop(playback, within: second)
    }

    @MainActor
    func testPlayerActuallyLoopsOnlyTheChosenRangeAndReleasesIt() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "squat-observed", withExtension: "mp4"))
        let playback = RepPlayback()
        defer { playback.clear() }
        let window = 4.375...6.375
        await playback.load(url: url, window: window, speed: 1, autoplay: false)
        XCTAssertTrue(playback.ready)
        XCTAssertFalse(playback.playing)
        XCTAssertTrue(playback.player.isMuted)
        let loop = try XCTUnwrap(playback.loop)
        playback.play(speed: 1)
        try await assertLoop(playback, within: window)
        playback.pause()
        XCTAssertEqual(playback.player.rate, 0)
        await playback.load(url: url, window: 7.5...9.25, speed: 0.5, autoplay: true)
        XCTAssertTrue(playback.ready)
        XCTAssertEqual(playback.player.defaultRate, 0.5)
        XCTAssertFalse(playback.loop === loop)
        playback.clear()
        XCTAssertNil(playback.player.currentItem)
        XCTAssertNil(playback.loop)
        XCTAssertFalse(playback.playing)
        await playback.load(url: url, window: 9...15, speed: 1, autoplay: true)
        XCTAssertFalse(playback.ready)
        XCTAssertTrue(playback.failed)
    }

    @MainActor
    func testSwitchingSegmentsLoopsOnlyOnTheChosenSideOfTheObservedStill() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "squat-observed", withExtension: "mp4"))
        let joints = [CGPoint(x: 0.61, y: 0.74), CGPoint(x: 0.50, y: 0.74), CGPoint(x: 0.56, y: 0.94)]
        let cycles = [
            ObservedCycle(start: 1.124333, bent: 1.499333, end: 3.249333,
                          bendFrame: BendFrame(time: 2.249333, angle: 61, points: joints, requestedTime: 2.291)),
            ObservedCycle(start: 7.499333, bent: 7.874333, end: 9.249333,
                          bendFrame: BendFrame(time: 8.249333, angle: 59, points: joints, requestedTime: 8.291))
        ]
        let review = MotionReview(start: 0.041, end: 9.874333, completions: cycles.map(\.end),
                                  visibleSamples: 80, samples: 80, interrupted: false, cycles: cycles)
        let split = try XCTUnwrap(RepComparison(review: review, confirmed: 2)?.breakdowns?.first)
        let playback = RepPlayback()
        defer { playback.clear() }
        await playback.load(url: url, window: split.range(for: .approach), speed: 1, autoplay: true)
        let approach = try XCTUnwrap(playback.loop)
        try await assertLoop(playback, within: 1.124333...2.249333)
        await playback.load(url: url, window: split.range(for: .returning), speed: 1, autoplay: true)
        XCTAssertFalse(playback.loop === approach)
        try await assertLoop(playback, within: 2.249333...3.249333)
    }

    @MainActor
    private func assertLoop(_ playback: RepPlayback, within window: ClosedRange<Double>) async throws {
        XCTAssertTrue(playback.ready)
        let loop = try XCTUnwrap(playback.loop)
        var seen = [Double]()
        for _ in 0..<160 {
            try await Task.sleep(for: .milliseconds(100))
            let time = playback.player.currentTime().seconds
            if time.isFinite && playback.player.timeControlStatus == .playing { seen.append(time) }
            if loop.loopCount >= 1 && seen.count >= 4 { break }
        }
        XCTAssertGreaterThanOrEqual(loop.loopCount, 1)
        XCTAssertGreaterThanOrEqual(seen.count, 4)
        XCTAssertTrue(seen.contains(where: window.contains), "No playback inside \(window): \(seen.prefix(12))")
        XCTAssertTrue(seen.allSatisfy { $0 >= window.lowerBound - 0.1 && $0 <= window.upperBound + 0.1 },
                      "Escaped interval \(window): \(seen.prefix(30))")
    }
}
