import AVFoundation
import CoreGraphics
import XCTest
#if os(iOS)
@testable import Fitness
#endif

final class RecordedMotionTests: XCTestCase {
    func testNextPoseDefaultsOnlyForSquats() {
        let asset = AVMutableComposition()
        for station in GymStation.allCases {
            let reader = ClipPoseReader(asset: asset, station: station.rawValue)
            XCTAssertEqual(reader.prepareNextPose, station == .rack || station == .airSquat)
            XCTAssertEqual(reader.batchSize, 8)
            XCTAssertTrue(reader.streamFrames)
            XCTAssertTrue(reader.parallelStationChecks)
        }
        XCTAssertFalse(ClipPoseReader(asset: asset, station: "未指定").prepareNextPose)
    }

    #if os(macOS)
    func testCancelledAnalysisCannotAdvanceTheNextSet() async throws {
        let url = try XCTUnwrap(Bundle(for: RecordedMotionTests.self).url(forResource: "squat-observed", withExtension: "mp4"))
        let asset = AVURLAsset(url: url)
        let reader = ClipPoseReader(asset: asset, station: GymStation.rack.rawValue)
        let seed = try await reader.frame(0)
        let person = try XCTUnwrap(seed.people.indices.first {
            abs(seed.people[$0].torso.center.x - 0.55) < 0.12 && seed.association.isDistinct($0)
        })
        // Cancel from the first progress callback, between accepted frames.
        // Isolate this in its own job so the XCTest itself remains active.
        let cancelled = Task {
            try await reader.analyze(seed: seed, index: person, duration: 4) { _ in
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }
        do {
            _ = try await cancelled.value
            XCTFail("取消后不得返回可保存的报告")
        } catch is CancellationError {}
        XCTAssertTrue(cancelled.isCancelled)
        let fresh = ClipPoseReader(asset: AVURLAsset(url: url), station: GymStation.rack.rawValue)
        let review = try await fresh.analyze(seed: seed, index: person, duration: 4) { _ in }
        XCTAssertEqual(review.completions.count, 1)
        XCTAssertFalse(review.interrupted)
        XCTAssertTrue((2.75...3.75).contains(try XCTUnwrap(review.completions.first)))
        XCTAssertLessThan(review.end, 4)
    }

    // Reopen the movie each run. Keep the counter, Vision settings, streaming
    // decoder, optical match, appearance checks and all timestamps unchanged.
    func testNextPoseTimingAndIdentity() async throws {
        let squat = CGPoint(x: 0.55, y: 0.57)
        let cases: [(String, GymStation, CGPoint, Int, Bool)] = [
            ("squat-observed", .rack, squat, 3, false),
            ("pushup-observed", .pushup, CGPoint(x: 0.44, y: 0.61), 3, false),
            ("squat-crossing", .rack, squat, 1, true),
            ("squat-frame-gap", .rack, squat, 1, true)
        ]
        for (name, station, target, count, interrupted) in cases {
            let url = try XCTUnwrap(Bundle(for: RecordedMotionTests.self).url(forResource: name, withExtension: "mp4"))
            var reference: MotionReview?
            var steps: [String] = []
            let modes: [Bool] = interrupted ? [false, true] : [false, true, true, false]
            for i in modes.indices {
                let prepare = modes[i]
                let asset = AVURLAsset(url: url)
                let duration = try await asset.load(.duration).seconds
                var reader = ClipPoseReader(asset: asset, station: station.rawValue)
                reader.prepareNextPose = prepare
                let seed = try await reader.frame(0)
                let distances = seed.people.map { hypot($0.torso.center.x - target.x, $0.torso.center.y - target.y) }
                let closest = try XCTUnwrap(distances.min())
                XCTAssertLessThan(closest, 0.24)
                let index = try XCTUnwrap(distances.firstIndex(of: closest))
                var trace: [String] = []
                let start = ProcessInfo.processInfo.systemUptime
                var review = try await reader.analyze(seed: seed, index: index, duration: duration,
                                                      trace: { trace.append($0) }) { _ in }
                let seconds = ProcessInfo.processInfo.systemUptime - start
                print("FITNESS_NEXT_POSE \(name) trial=\(i) ahead=\(prepare) seconds=\(seconds) samples=\(review.samples) reps=\(review.completions) end=\(review.end)")
                review.processingSeconds = nil
                XCTAssertEqual(review.completions.count, count)
                XCTAssertEqual(review.interrupted, interrupted)
                XCTAssertFalse(trace.isEmpty)
                if let reference {
                    XCTAssertEqual(reference, review, "回位、定格、姿态提示和中断处都应保持不变")
                    XCTAssertEqual(trace, steps, "每一帧中的跟踪对象和证据都必须相同")
                } else {
                    reference = review
                    steps = trace
                }
            }
        }
    }
    #endif

    func testAdditionalLegPressViewRequiresCurrentLimbAndContinuousIdentity() {
        func pose(shoulderShift: CGFloat = 0, hipShift: CGFloat = 0, shoulder: Double = 0.6,
                  hip: Double = 0.5, ankle: Double = 0.45) -> StationPose {
            var joints = Array(repeating: StationJoint(point: .zero, score: 0), count: 17)
            for side in 0...1 {
                let dx = CGFloat(side) * 6
                joints[5+side] = StationJoint(point: CGPoint(x: 40+dx+shoulderShift, y: 122), score: shoulder)
                joints[11+side] = StationJoint(point: CGPoint(x: 66+dx+hipShift, y: 172), score: hip)
                joints[13+side] = StationJoint(point: CGPoint(x: 60+dx, y: 123), score: 0.6)
                joints[15+side] = StationJoint(point: CGPoint(x: 112+dx, y: 110), score: ankle)
            }
            return StationPose(joints: joints)
        }
        let previous = pose(), fixed = pose(hip: 0.21)
        XCTAssertNil(fixed.torso(lockedTo: previous, previous: previous, legPress: true))
        func recover(_ candidate: StationPose, from original: StationPose) -> CGPoint? {
            candidate.recoveredLegPressCenter(fixed: original, previous: previous, seed: previous)
        }
        XCTAssertNotNil(recover(pose(shoulderShift: 2, hipShift: 5), from: fixed))
        XCTAssertNil(recover(previous, from: pose(shoulderShift: 13, hip: 0.21)))
        XCTAssertNil(recover(previous, from: pose(shoulder: 0.34, hip: 0.21)))
        XCTAssertNil(recover(previous, from: pose(hip: 0.19)))
        XCTAssertNil(recover(pose(shoulderShift: 15), from: fixed))
        func farShoulder(_ shift: CGFloat, ankle: Double = 0.45) -> StationPose {
            var joints = pose(ankle: ankle).joints
            joints[6] = StationJoint(point: CGPoint(x: 46 + shift, y: 122), score: 0.6)
            return StationPose(joints: joints)
        }
        XCTAssertNotNil(recover(farShoulder(13), from: farShoulder(6)))
        XCTAssertNotNil(recover(farShoulder(13), from: farShoulder(8.25)))
        XCTAssertNil(recover(farShoulder(13), from: farShoulder(8.5)))
        XCTAssertNil(recover(farShoulder(13, ankle: 0.38), from: farShoulder(6)))
        XCTAssertNil(recover(farShoulder(13), from: farShoulder(10)))
        XCTAssertNil(recover(farShoulder(13), from: farShoulder(4)))
        XCTAssertNil(recover(pose(shoulderShift: 13), from: pose(shoulderShift: 6)))
        XCTAssertNil(recover(pose(hipShift: 17), from: fixed))
        XCTAssertNil(recover(pose(hip: 0.21), from: fixed))
        XCTAssertNil(recover(pose(ankle: 0.32), from: fixed))
        let hidden = pose(hip: 0.31, ankle: 0.29)
        func identity(_ p: StationPose, gap: Double) -> CGPoint? {
            p.identityOnlyCenter(fixed: fixed, previous: previous, seed: previous, gap: gap)
        }
        XCTAssertNotNil(identity(hidden, gap: 0.125))
        XCTAssertNil(identity(hidden, gap: 0.375))
        XCTAssertNil(identity(pose(shoulderShift: 14), gap: 0.125))
        XCTAssertNil(identity(pose(hipShift: 14), gap: 0.125))
        XCTAssertNil(identity(pose(hip: 0.16), gap: 0.125))
        XCTAssertTrue(hidden.corroboratesLeg(of: pose(hip: 0.29), left: true))
        XCTAssertFalse(hidden.corroboratesLeg(of: pose(hip: 0.21), left: true))
        XCTAssertFalse(hidden.corroboratesLeg(of: pose(ankle: 0.1), left: true))
        XCTAssertFalse(hidden.corroboratesLeg(of: pose(hipShift: 20), left: false))
    }

    func testPreviewSearchHasNoAuthorityToPickAPersonOrCrossTheSelectedEnd() async throws {
        XCTAssertEqual(ClipPreviewReader.searchTimes(after: 0.25, through: 2.5),
                       [0.5, 0.75, 1, 1.25, 2.25, 2.5])
        XCTAssertEqual(ClipPreviewReader.searchTimes(after: 0, through: 0.5), [0.25, 0.5])
        XCTAssertEqual(ClipPreviewReader.searchTimes(after: 4, through: 4.1), [4.1])
        XCTAssertEqual(ClipPreviewReader.searchTimes(after: 0, through: 30),
                       [0.25, 0.5, 0.75, 1, 2, 3, 4, 5, 6, 7, 8])
        XCTAssertEqual(ClipPreviewReader.searchTimes(after: 1.25, through: 30).last, 9.25)
        XCTAssertEqual(ClipPreviewReader.searchTimes(after: 4.5, through: 4.5), [])
        XCTAssertEqual(ClipPreviewReader.searchTimes(after: .nan, through: 2), [])
        #if os(macOS)
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "squat-two-lanes", withExtension: "mp4"))
        let reader = ClipPreviewReader(url: url, station: GymStation.rack.rawValue)
        let length = try await reader.duration()
        let last = ClipWindow(start: 0, end: 4.75).lastStart(duration: length)
        let result = try await reader.nextStart(after: 0, through: last)
        let hit = try XCTUnwrap(result)
        let time = hit.requestedTime
        XCTAssertTrue(time > 0 && time <= last)
        let frame = hit.frame
        let still = try await reader.decode(at: time)
        XCTAssertEqual(still.time, frame.time, accuracy: 1.0 / 600)
        let fresh = try await reader.identify(still)
        let valid = try await reader.usablePeople(in: fresh)
        XCTAssertEqual(hit.usable, valid)
        let choices = frame.people.indices.filter { frame.association.isDistinct($0) }
        XCTAssertGreaterThanOrEqual(choices.count, 2)
        var usable = 0
        for i in choices {
            if await reader.canStart(frame, index: i) { usable += 1 }
        }
        XCTAssertGreaterThanOrEqual(usable, 1)
        print("FITNESS_PREVIEW_SEARCH second=\(time) choices=\(choices.count) usable=\(usable)")
        let cancelled = Task { try await reader.nextStart(after: 0, through: last) }
        cancelled.cancel()
        do {
            _ = try await cancelled.value
            XCTFail("取消查找后不能交付过期画面")
        } catch is CancellationError {}
        #endif
    }

    func testSearchRegionRejectsBystandersAndAmbiguousEvenWhenOnlyOneIsUsable() throws {
        let size = CGSize(width: 400, height: 200)
        let region = try XCTUnwrap(ClipSearchArea(tap: CGPoint(x: 300, y: 50), size: size))
        XCTAssertEqual(region.center, CGPoint(x: 0.75, y: 0.75))
        XCTAssertEqual(region.overlay(in: size).midY, 50, accuracy: 0.01)
        XCTAssertEqual(region.overlay(in: size).midX, 300, accuracy: 0.01)
        let edge = try XCTUnwrap(ClipSearchArea(tap: .zero, size: size))
        XCTAssertEqual(edge.overlay(in: size).minX, 0, accuracy: 0.01)
        XCTAssertEqual(edge.overlay(in: size).minY, 0, accuracy: 0.01)
        XCTAssertNil(ClipSearchArea(tap: .zero, size: .zero))
        XCTAssertNil(ClipSearchArea(tap: CGPoint(x: -1, y: 0), size: size))
        XCTAssertNil(ClipSearchArea(tap: CGPoint(x: 5, y: CGFloat.nan), size: size))
        func people(_ xs: [CGFloat]) -> PoseAssociation {
            let torsos = xs.map { TorsoLocation(center: CGPoint(x: $0, y: 0.75), span: 0.12) }
            let boxes = xs.map { CGRect(x: $0 - 0.04, y: 0.67, width: 0.08, height: 0.16) }
            return PoseAssociation(torsos: torsos, boxes: boxes)
        }
        XCTAssertFalse(region.accepts(people([0.25]), usable: [0]))
        XCTAssertFalse(region.accepts(people([0.25, 0.75]), usable: [0]))
        XCTAssertTrue(region.accepts(people([0.25, 0.75]), usable: [0, 1]))
        XCTAssertTrue(region.accepts(people([0.75, 0.25]), usable: [0]))
        XCTAssertFalse(region.accepts(people([0.66, 0.83]), usable: [0]))
        XCTAssertFalse(region.accepts(people([0.66, 0.83]), usable: [0, 1]))
        XCTAssertFalse(region.accepts(people([0.60, 0.62]), usable: [1]))
    }

    #if os(macOS)
    func testLocationSearchFindsTheSetupBeforeTheFirstSecondAndNeverFallsBack() async throws {
        let cases: [(String, GymStation, CGPoint)] = [
            ("bench-occluded", .bench, CGPoint(x: 0.53, y: 0.45)),
            ("legpress-following", .legPress, CGPoint(x: 0.29, y: 0.44))
        ]
        for (name, station, target) in cases {
            let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: "mp4"))
            let reader = ClipPreviewReader(url: url, station: station.rawValue)
            let size = CGSize(width: 360, height: 204)
            let area = try XCTUnwrap(ClipSearchArea(tap: CGPoint(x: size.width * target.x,
                y: size.height * (1 - target.y)), size: size))
            let empty = try XCTUnwrap(ClipSearchArea(tap: CGPoint(x: 355, y: 9), size: size))
            let miss = try await reader.nextStart(after: 0, through: 0.5, area: empty)
            XCTAssertNil(miss, "指定区域没人时，不能把区域外的清晰人物当作搜索结果")
            let result = try await reader.nextStart(after: 0, through: 0.75, area: area)
            let hit = try XCTUnwrap(result)
            XCTAssertTrue([0.25, 0.5, 0.75].contains(hit.requestedTime))
            XCTAssertTrue(area.accepts(hit.frame.association, usable: hit.usable))
            let candidates = hit.usable.filter { area.bounds.contains(hit.frame.people[$0].torso.center) }
            XCTAssertEqual(candidates.count, 1)
            let index = try XCTUnwrap(candidates.first)
            let tap = ClipAnalysisSelection(requestedTime: hit.requestedTime, frameTime: hit.frame.time,
                                            torso: hit.frame.people[index].torso)
            let reopened = ClipPoseReader(asset: AVURLAsset(url: url), station: station.rawValue)
            let duration = try await reader.duration()
            let review = try await reopened.analyze(selection: tap, duration: duration) { _ in }
            XCTAssertEqual(review.completions.count, 1)
            let end = try XCTUnwrap(review.completions.first)
            if station == .bench {
                XCTAssertTrue((2.1...2.6).contains(end))
                XCTAssertTrue(review.interrupted)
                XCTAssertTrue((2.75...3.65).contains(review.end))
            } else {
                XCTAssertTrue((3.66...4.25).contains(end))
                XCTAssertFalse(review.interrupted)
            }
            print("FITNESS_AREA_SEARCH \(name) start=\(hit.requestedTime) people=\(hit.frame.people.count) outside=none return=\(end) interrupted=\(review.interrupted)")
        }
    }
    #endif

    func testSingleAngleSpikeDoesNotCountOrPolluteOtherCycles() throws {
        func check(_ values: [Double]) -> MotionReview {
            var track = BilateralMovementTrack()
            for (i, angle) in values.enumerated() {
                let sample = LimbSample(angle: angle, score: 0.95)
                track.add(left: sample, right: sample, at: Double(i) / 8)
            }
            return track.review(start: 0, end: Double(values.count - 1) / 8,
                                samples: values.count, stop: nil, processingSeconds: 0)
        }
        let mixed = check([165, 135, 88, 125, 130, 165, 165, 126, 95, 85, 130, 160])
        XCTAssertEqual(mixed.completions, [1.375])
        XCTAssertEqual(mixed.unconfirmedBendTime, 0.25)
        XCTAssertEqual(mixed.reviewLink.time, 0)
        XCTAssertTrue(mixed.needsCoverageReview)
        XCTAssertTrue(mixed.headline.contains("待核对"))
        let real = check([160, 110, 99, 120, 165, 155, 95, 114, 140, 160])
        XCTAssertEqual(real.completions, [0.5, 1.125])
        XCTAssertNil(real.unconfirmedBendTime)
        XCTAssertNotNil(real.comparableTempo(confirmed: 2))
        let isolated = check([160, 98, 130, 160, 160, 130, 100, 135, 160])
        XCTAssertEqual(isolated.completions, [])
        XCTAssertEqual(isolated.unconfirmedBendTime, 0.125)
        XCTAssertNil(isolated.comparableTempo(confirmed: nil))
    }

    func testSelectedWindowBoundsBothTrackersWithoutRewritingTheMovie() async throws {
        let cases: [(String, GymStation, CGPoint, Double, Double, ClosedRange<Double>)] = [
            ("squat-observed", .rack, CGPoint(x: 0.55, y: 0.57), 0.5, 4.75, 2.75...3.75),
            ("bench-observed", .bench, CGPoint(x: 0.53, y: 0.45), 0, 3.25, 2.1...2.6)
        ]
        for (name, station, target, start, end, expected) in cases {
            let url = try XCTUnwrap(Bundle(for: RecordedMotionTests.self).url(forResource: name, withExtension: "mp4"))
            let original = try Data(contentsOf: url)
            let asset = AVURLAsset(url: url)
            let duration = try await asset.load(.duration).seconds
            XCTAssertGreaterThan(duration, end)
            let reader = ClipPoseReader(asset: asset, station: station.rawValue)
            let initial = try await seedFrame(reader)
            let seed: PoseFrame
            if start > 0 { seed = try await reader.frame(start) } else { seed = initial }
            let torso = try XCTUnwrap(seed.people.map(\.torso).min { a, b in
                hypot(a.center.x - target.x, a.center.y - target.y) < hypot(b.center.x - target.x, b.center.y - target.y)
            })
            let job = ClipAnalysisSelection(requestedTime: start, frameTime: seed.time, torso: torso, requestedEnd: end)
            let restored = try JSONDecoder().decode(ClipAnalysisSelection.self, from: JSONEncoder().encode(job))
            let report = try await reader.analyze(selection: restored, duration: duration) { _ in }
            print("FITNESS_WINDOW \(name) start=\(report.start) end=\(report.end) samples=\(report.samples) returns=\(report.completions) seconds=\(report.processingSeconds ?? -1)")
            XCTAssertEqual(report.requestedStart, start)
            XCTAssertEqual(report.requestedEnd, end)
            XCTAssertEqual(report.start, seed.time)
            XCTAssertFalse(report.interrupted)
            XCTAssertLessThan(report.end, end)
            XCTAssertGreaterThan(report.end, end - 0.3)
            XCTAssertEqual(report.completions.count, 1)
            XCTAssertTrue(expected.contains(try XCTUnwrap(report.completions.first)))
            XCTAssertTrue(report.headline.contains("整组待核对"))
            XCTAssertEqual(try Data(contentsOf: url), original)
            #if os(macOS)
            if name == "squat-observed" {
                // Reuse this real first rep. Simulate losing the subject at the
                // cut, then skip the second return in the same, unedited movie.
                let interrupted = MotionReview(start: report.start, end: report.end,
                                               completions: report.completions, visibleSamples: report.visibleSamples,
                                               samples: report.samples, interrupted: true,
                                               cycles: report.cycles, stopReason: .personMissing,
                                               requestedStart: report.requestedStart, requestedEnd: 9.75)
                try await checkSquatReselection(interrupted, reader: reader, duration: duration,
                                                target: target, finalReturn: 8.75...9.75)
            }
            #endif
        }
    }

    func testSameVideoCountsOnlyTheExplicitlySelectedLane() async throws {
        let url = try XCTUnwrap(Bundle(for: RecordedMotionTests.self).url(forResource: "squat-two-lanes", withExtension: "mp4"))
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        let reader = ClipPoseReader(asset: asset, station: GymStation.rack.rawValue)
        let seed = try await seedFrame(reader)
        let people = seed.association
        let lanes: [(CGFloat, [ClosedRange<Double>])] = [
            (0.25, [2.75...3.75, 5.75...6.75]),
            (0.75, [4.75...5.75])
        ]
        for (center, windows) in lanes {
            let candidates = people.previewOrder.filter {
                abs(people.torsos[$0].center.x - center) < 0.12 && people.isDistinct($0)
            }
            XCTAssertEqual(candidates.count, 1, "两侧都应有且只有一位可选训练者")
            let index = try XCTUnwrap(candidates.first)
            let selection = ClipAnalysisSelection(requestedTime: 0, frameTime: seed.time, torso: people.torsos[index])
            let restored = try JSONDecoder().decode(ClipAnalysisSelection.self, from: JSONEncoder().encode(selection))
            let pause = await MidSetPause()
            var worker = ClipPoseReader(asset: AVURLAsset(url: url), station: GymStation.rack.rawValue)
            worker.activity = pause.activity
            let review = try await worker.analyze(selection: restored, duration: duration) { fraction in
                await pause.observe(fraction)
            }
            let parked = await pause.didReachCheckpoint
            XCTAssertTrue(parked, "必须实际暂停在两帧之间才算覆盖恢复路径")
            print("FITNESS_RESUMED_LANE x=\(center) parked=\(parked)")
            print("FITNESS_LANE x=\(center) returns=\(review.completions) end=\(review.end) stop=\(String(describing: review.stopReason))")
            XCTAssertTrue(review.hasUsableCoverage)
            XCTAssertFalse(review.needsCoverageReview)
            XCTAssertFalse(review.interrupted)
            XCTAssertGreaterThan(review.end, duration - 0.3)
            XCTAssertEqual(review.completions.count, windows.count)
            for (time, window) in zip(review.completions, windows) {
                XCTAssertTrue(window.contains(time), "训练者 \(center) 的回位时间 \(time) 不在人工核对的 \(window) 内")
            }
        }
    }

    func testMissingVideoIntervalPreservesOnlyRepetitionsBeforeTheCut() async throws {
        try await check("squat-frame-gap", station: .rack, target: CGPoint(x: 0.55, y: 0.57),
                        completionWindows: [2.75...3.75], interruptedAt: 3.75...4.05, expectedStop: .frameGap)
        try await check("bench-frame-gap", station: .bench, target: CGPoint(x: 0.53, y: 0.45),
                        completionWindows: [2.1...2.6], interruptedAt: 2.5...2.80, expectedStop: .frameGap)
    }

    func testPushupAgainstThreeObservedReturns() async throws {
        try await check("pushup-observed", station: .pushup, target: CGPoint(x: 0.44, y: 0.61),
                        completionWindows: [3.15...3.85, 6.7...7.35, 10.20...10.95])
    }

    func testCablePulldownAgainstTwoObservedReturns() async throws {
        try await check("pulldown-observed", station: .cable, target: CGPoint(x: 0.39, y: 0.29),
                        completionWindows: [3.9...4.55, 7.35...7.95])
    }

    func testCablePulldownStopsWhenAnotherExerciserCrossesTheSeat() async throws {
        try await check("pulldown-occluded", station: .cable, target: CGPoint(x: 0.39, y: 0.29),
                        completionWindows: [3.9...4.55], interruptedAt: 4.75...5.65)
    }

    func testSquatStopsWhenTheSelectedLifterIsCoveredAndThenReappears() async throws {
        try await check("squat-crossing", station: .rack, target: CGPoint(x: 0.55, y: 0.57),
                        completionWindows: [2.75...3.75], interruptedAt: 3.75...5.2)
    }

    func testBarbellSquatAgainstThreeObservedCycles() async throws {
        try await check("squat-observed", station: .rack, target: CGPoint(x: 0.55, y: 0.57),
                        completionWindows: [2.75...3.75, 5.75...6.75, 8.75...9.75])
    }

    // Same observed source validates the shared knee-cycle decoder only.
    // This does not replace field tests with an unweighted lifter.
    func testFreeSquatUsesTheKneeDecoderWithoutNeedingARackStation() async throws {
        try await check("squat-observed", station: .airSquat, target: CGPoint(x: 0.55, y: 0.57),
                        completionWindows: [2.75...3.75, 5.75...6.75, 8.75...9.75])
    }

    func testLegPressDirectionAlwaysFollowsTheSameLimb() {
        for sign: CGFloat in [-1, 1] {
            func start(_ knee: CGFloat, _ foot: CGFloat, _ height: CGFloat = 70) -> Bool {
                ClipPoseReader.legPressStart(shoulder: CGPoint(x: 150 - sign * 60, y: 85),
                    hip: CGPoint(x: 150, y: 10), knee: CGPoint(x: 150 + sign * knee, y: 50),
                    ankle: CGPoint(x: 150 + sign * foot, y: height))
            }
            XCTAssertTrue(start(60, 120))
            XCTAssertFalse(start(-60, 120))
            XCTAssertFalse(start(60, -120))
            XCTAssertFalse(start(60, 120, 6))
            XCTAssertFalse(start(110, 40))
        }
    }

    #if os(macOS)
    func testOppositeSideLegPress() async throws {
        try await check("legpress-opposite", station: .legPress, target: CGPoint(x: 0.72, y: 0.35),
                        completionWindows: [4.45...4.95])
    }

    func testOppositeSidePulldown() async throws {
        try await check("pulldown-opposite", station: .cable, target: CGPoint(x: 0.61, y: 0.29),
                        completionWindows: [3.9...4.55, 7.35...7.95])
    }

    func testOppositeSideBench() async throws {
        try await check("bench-opposite", station: .bench, target: CGPoint(x: 0.47, y: 0.45),
                        completionWindows: [2.1...2.6, 3.95...4.5, 5.85...6.4])
    }
    #endif

    func testInclinedLegPressAgainstOneObservedReturn() async throws {
        try await check("legpress-observed", station: .legPress, target: CGPoint(x: 0.28, y: 0.35),
                        completionWindows: [4.45...4.95])
    }

    func testLegPressOnASeparateEarlierSet() async throws {
        // This closer crop cuts off the top of the head. If none of its four
        // pre-bend positions is selectable, a restored tap must fail as well.
        try await check("legpress-earlier", station: .legPress, target: CGPoint(x: 0.37, y: 0.42),
                        completionWindows: [3.60...4.40], setupSteps: 3, allowMissingSubject: true)
    }

    #if os(macOS)
    func testLegPressOnANonOverlappingLaterReturn() async throws {
        try await check("legpress-following", station: .legPress, target: CGPoint(x: 0.29, y: 0.44),
                        completionWindows: [3.66...4.25], setupSteps: 3)
    }
    #endif

    func testLegPressSetupRejectsStandingSquatAndOffFrameCoordinates() async throws {
        XCTAssertTrue(ClipPoseReader.insideFrame(CGPoint(x: 0, y: 1)))
        XCTAssertFalse(ClipPoseReader.insideFrame(CGPoint(x: -0.01, y: 0.3)))
        XCTAssertFalse(ClipPoseReader.insideFrame(CGPoint(x: 0.1, y: CGFloat.nan)))
        #if os(macOS)
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "squat-observed", withExtension: "mp4"))
        let station = GymStation.legPress.rawValue
        let preview = ClipPreviewReader(url: url, station: station)
        let reader = ClipPoseReader(asset: AVURLAsset(url: url), station: station)
        let standing = try await seedFrame(reader)
        XCTAssertFalse(standing.people.isEmpty)
        for index in standing.people.indices {
            let accepted = await preview.canStart(standing, index: index)
            XCTAssertFalse(accepted, "选择腿举不能把站立深蹲当作斜轨腿举")
            guard standing.association.isDistinct(index) else { continue }
            do {
                _ = try await reader.analyze(seed: standing, index: index, duration: 1.5) { _ in }
                XCTFail("重开任务时也应拒绝错误的机位")
            } catch is ClipSelectionLost {}
        }
        print("FITNESS_LEG_REJECT standing=\(standing.people.count)")
        #endif
    }

    func testLegPressStopsWhenAnotherLifterCoversTheSeat() async throws {
        try await check("legpress-occluded", station: .legPress, target: CGPoint(x: 0.28, y: 0.35),
                        completionWindows: [], interruptedAt: 1.25...1.75)
    }

    func testRotatedLegPressPoseMapsBackToVideoCoordinates() throws {
        let width = 160, height = 90
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                             bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let image = try XCTUnwrap(context.makeImage())
        let upright = CGPoint(x: 0.25, y: 0.42)
        let same = try XCTUnwrap(PoseInput(image))
        XCTAssertEqual(same.sourceLocation(of: upright), upright)
        let flipped = try XCTUnwrap(PoseInput(image, reflected: true))
        let original = try XCTUnwrap(flipped.sourceLocation(of: CGPoint(x: 1 - upright.x, y: upright.y)))
        XCTAssertEqual(original.x, upright.x, accuracy: 0.001)
        XCTAssertEqual(original.y, upright.y, accuracy: 0.001)
        let both = try XCTUnwrap(PoseInput(image, rotating: .pi / 2, reflected: true))
        let restored = try XCTUnwrap(both.sourceLocation(of: CGPoint(x: 1 - upright.y, y: 1 - upright.x)))
        XCTAssertEqual(restored.x, upright.x, accuracy: 0.01)
        XCTAssertEqual(restored.y, upright.y, accuracy: 0.01)
        let turned = try XCTUnwrap(PoseInput(image, rotating: .pi / 2))
        let fromTurn = try XCTUnwrap(turned.sourceLocation(of: CGPoint(x: 1 - upright.y, y: upright.x)))
        XCTAssertEqual(fromTurn.x, upright.x, accuracy: 0.01)
        XCTAssertEqual(fromTurn.y, upright.y, accuracy: 0.01)
        let diagonal = try XCTUnwrap(PoseInput(image, rotating: .pi / 4))
        XCTAssertNil(diagonal.sourceLocation(of: CGPoint(x: 0.01, y: 0.01)))
    }

    func testObliqueLegPressCountsOnlyObservedReturnsOrRequestsReview() async throws {
        try await check("legpress-oblique", station: .legPress, target: CGPoint(x: 0.39, y: 0.34),
                        completionWindows: [3.30...4.12, 6.10...7.10, 8.72...9.23],
                        allowExplicitReview: true)
    }

    func testBarbellBenchAgainstThreeObservedCycles() async throws {
        try await check("bench-observed", station: .bench, target: CGPoint(x: 0.53, y: 0.45),
                        completionWindows: [2.1...2.6, 3.95...4.5, 5.85...6.4])
    }

    func testBenchStopsWhenAnotherExerciserCoversTheSelectedPerson() async throws {
        try await check("bench-occluded", station: .bench, target: CGPoint(x: 0.53, y: 0.45),
                        completionWindows: [2.1...2.6], interruptedAt: 2.75...3.65, setupSteps: 2)
    }

    func testForeshortenedBenchCountsOnlyObservedReturnsOrRequestsReview() async throws {
        try await check("bench-front-view", station: .bench, target: CGPoint(x: 0.55, y: 0.34),
                        completionWindows: [1.2...1.75, 2.95...3.6, 4.65...5.25, 6.3...6.71],
                        allowExplicitReview: true)
    }

    private func seedFrame(_ reader: ClipPoseReader) async throws -> PoseFrame {
        do {
            return try await reader.frame(0)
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
    }

    #if os(macOS)
    // Alternate order to balance warm caches. Use a fresh movie and verify the
    // subject each time, with tracing off. Keep timings out of pass/fail criteria.
    private func compareFrameChecks(_ name: String, url: URL, station: GymStation,
                                    selection: ClipAnalysisSelection, expected: MotionReview) async throws {
        for (trial, concurrent) in [false, true, true, false].enumerated() {
            let start = ProcessInfo.processInfo.systemUptime
            let asset = AVURLAsset(url: url)
            let duration = try await asset.load(.duration).seconds
            // Leg press previously decoded one image per request and ran
            // both checks serially. Other stations already streamed frames.
            let size: Int? = station == .legPress && !concurrent ? 1 : nil
            var reader = ClipPoseReader(asset: asset, station: station.rawValue, batchSize: size)
            reader.parallelTracking = concurrent
            reader.parallelStationChecks = concurrent
            var result = try await reader.analyze(selection: selection, duration: duration) { _ in }
            let elapsed = ProcessInfo.processInfo.systemUptime - start
            result.processingSeconds = nil
            XCTAssertEqual(result, expected, "同帧并行不能改变整段的回位、关节、选人或中断位置")
            print("FITNESS_FRAME_CHECKS \(name) trial=\(trial) parallel=\(concurrent) seconds=\(elapsed) samples=\(result.samples)")
        }
    }
    #endif

    private func check(_ name: String, station: GymStation, target: CGPoint,
                       completionWindows: [ClosedRange<Double>], interruptedAt: ClosedRange<Double>? = nil,
                       expectedStop: TrackingStop? = nil, allowExplicitReview: Bool = false,
                       setupSteps: Int = 0, allowMissingSubject: Bool = false) async throws {
        let url = try XCTUnwrap(Bundle(for: RecordedMotionTests.self).url(forResource: name, withExtension: "mp4"))
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        let reader = ClipPoseReader(asset: asset, station: station.rawValue)
        var seed = try await seedFrame(reader)
        var requested = 0.0
        if setupSteps > 0 {
            let preview = ClipPreviewReader(url: url, station: station.rawValue)
            var selectable = false
            // Same quarter-second steps as the picker, before the first
            // bend. A different, visible person is never the intended tap.
            for step in 0...setupSteps {
                requested = Double(step) / 4
                if step > 0 { seed = try await reader.frame(requested) }
                for i in seed.people.indices {
                    let location = seed.people[i].torso.center
                    guard hypot(location.x - target.x, location.y - target.y) < 0.18 else { continue }
                    if await preview.canStart(seed, index: i) { selectable = true }
                }
                print("FITNESS_SETUP_SCAN \(name) t=\(requested) people=\(seed.people.count) usable=\(selectable)")
                if selectable { break }
                // Verify that reopening an absent subject cannot start the
                // analysis on a bystander who happened to be detected.
                let near = seed.people.first {
                    hypot($0.torso.center.x - target.x, $0.torso.center.y - target.y) < 0.18
                }
                let box = near?.torso ?? TorsoLocation(center: target, span: 0.35)
                let stale = ClipAnalysisSelection(requestedTime: requested, frameTime: seed.time, torso: box)
                do {
                    _ = try await reader.analyze(selection: stale, duration: duration) { _ in }
                    XCTFail("不可选画面不能通过恢复任务绕过选人")
                } catch is ClipSelectionLost {}
            }
            if !selectable && allowMissingSubject {
                print("FITNESS_RECORDED_MOTION \(name) declined at all pre-bend positions, manual count required")
                return
            }
            guard selectable else { XCTFail("在准备姿势中没有可选的训练者"); return }
        }
        // This is the subject selected by a tap, not an automatic choice of
        // whoever moves most. The coordinates refer to the stored crop.
        let choices = seed.people.indices.map { i in
            (index: i, distance: hypot(seed.people[i].torso.center.x - target.x, seed.people[i].torso.center.y - target.y))
        }.sorted { $0.distance < $1.distance }
        if allowExplicitReview && choices.isEmpty && station != .legPress {
            print("FITNESS_RECORDED_MOTION \(name) declined at selection: no distinct person")
            return
        }
        let chosen = try XCTUnwrap(choices.first, "Vision 没有在起始画面检测到训练者")
        guard chosen.distance < 0.24 else {
            XCTFail("检测到的人偏离人工标注的训练者，不能改选旁人")
            return
        }
        var steps = [String]()
        let review: MotionReview
        if station == .legPress {
            XCTAssertEqual(reader.batchSize, 8)
            XCTAssertTrue(reader.streamFrames && reader.parallelStationChecks)
            let preview = ClipPreviewReader(url: url, station: station.rawValue)
            let still = try await preview.decode(at: requested)
            let candidate = try await preview.identify(still)
            let targetTorso = seed.people[chosen.index].torso
            let tap = ClipAnalysisSelection(requestedTime: requested, frameTime: seed.time, torso: targetTorso)
            let index = try XCTUnwrap(tap.selectedPerson(at: candidate.time, in: candidate.association))
            let canStart = await preview.canStart(candidate, index: index)
            let joints = candidate.people[index].joints.map { key, value in
                "\(key)=\(value.location),\(value.confidence)"
            }.sorted()
            print("FITNESS_LEG_SELECTION \(name) enabled=\(canStart) people=\(candidate.people.count) \(joints)")
            if !canStart && allowExplicitReview {
                do {
                    _ = try await reader.analyze(selection: tap, duration: duration) { _ in }
                    XCTFail("预览拒绝的机位不能在重启后开始计数")
                } catch is ClipSelectionLost {}
                return
            }
            XCTAssertTrue(canStart, "侧拍实拍必须能从选人界面开始分析")
        }
        if station == .pushup || station == .legPress {
            let selection = ClipAnalysisSelection(requestedTime: requested, frameTime: seed.time,
                                                  torso: seed.people[chosen.index].torso)
            let restored = try JSONDecoder().decode(ClipAnalysisSelection.self, from: JSONEncoder().encode(selection))
            let restartedReader = ClipPoseReader(asset: AVURLAsset(url: url), station: station.rawValue)
            review = try await restartedReader.analyze(selection: restored, duration: duration,
                                                       trace: { steps.append($0) }) { _ in }
        } else {
            review = try await reader.analyze(seed: seed, index: chosen.index, duration: duration,
                                              trace: { steps.append($0) }) { _ in }
        }
        let observedSteps = steps
        if review.interrupted != (interruptedAt != nil) || review.completions.count != completionWindows.count {
            // Inspect all detected people, including the remainder after an interruption,
            // without ever assigning these extra observations to the user's report.
            for quarter in 0..<Int(ceil(duration * 4)) {
                let time = Double(quarter) / 4
                guard let frame = try? await reader.frame(time) else { continue }
                let observed = frame.people.map { person -> String in
                    let left = reader.angle(person, side: .left, image: frame.image)?.angle
                    let right = reader.angle(person, side: .right, image: frame.image)?.angle
                    return "\(person.torso.center) L=\(left.map { Int($0) } ?? -1) R=\(right.map { Int($0) } ?? -1)"
                }
                steps.append("probe time=\(frame.time) poses=\(observed)")
            }
            if station == .legPress {
                for sample in steps where sample.hasPrefix("station frame") { print("FITNESS_LEG_FRAME \(name) \(sample)") }
            }
            if let crop = steps.first(where: { $0.hasPrefix("station crop") }) { print("FITNESS_CROP \(name) " + crop) }
            if station != .rack { print("FITNESS_STATION_TRACK \(name) " + steps.filter { $0.hasPrefix("station") }.suffix(6).joined(separator: " | ")) }
            print("FITNESS_MOTION_LAST_MATCH \(name) " + (steps.last(where: { $0.hasPrefix("time=") }) ?? "no step"))
            print("FITNESS_MOTION_POSES \(name) " + steps.filter { $0.hasPrefix("probe") }.joined(separator:" | "))
        }
        let bends = review.cycles?.enumerated().compactMap { index, cycle -> RepBend? in
            guard let frame = cycle.bendFrame else { return nil }
            return RepBend(index: index, frame: frame)
        } ?? []
        if name == "bench-observed" || name == "squat-observed" {
            XCTAssertFalse(review.bendHighlights.isEmpty, "清晰侧拍应可以从报告直接查看一次动作定格")
        }
        for rep in bends {
            let image = try await rep.frame.still(from: url)
            let still = try XCTUnwrap(image)
            let points = rep.frame.points.map { CGPoint(x: $0.x * CGFloat(still.width), y: $0.y * CGFloat(still.height)) }
            XCTAssertEqual(points.count, 3)
            guard points.count == 3 else { continue }
            let angle = try XCTUnwrap(JointGeometry.angle(from: points[0], through: points[1], to: points[2]))
            XCTAssertEqual(angle, rep.frame.angle, accuracy: 1, "显示帧上的连线应与报告角度一致")
            if name == "bench-observed", rep.index < 3 {
                let observed = [1.50, 3.38, 5.25]
                XCTAssertEqual(rep.frame.time, observed[rep.index], accuracy: 0.38, "应接近人工复核的卧推低位")
            }
        }
        if ["squat-observed", "bench-observed", "pushup-observed", "pulldown-observed"].contains(name) {
            let observed = try XCTUnwrap(review.comparableTempo(confirmed: nil), "清晰侧拍应可以逐次比较往返用时")
            XCTAssertEqual(observed.cycles.count, completionWindows.count)
            XCTAssertNil(review.unconfirmedBendTime)
            let total = observed.durations.reduce(0, +)
            XCTAssertLessThanOrEqual(total, review.end - review.start)
            print("FITNESS_TEMPO \(name) durations=\(observed.durations) median=\(observed.median) spread=\(observed.spread)")
        }
        let diagnostics = XCTAttachment(string: steps.joined(separator: "\n"))
        diagnostics.name = name + "-tracking.txt"
        diagnostics.lifetime = .keepAlways
        add(diagnostics)
        let encoded = try JSONEncoder().encode(review)
        let attachment = XCTAttachment(data: encoded, uniformTypeIdentifier: "public.json")
        attachment.name = name + "-review.json"
        attachment.lifetime = .keepAlways
        add(attachment)
        print("FITNESS_RECORDED_MOTION \(name) expected=\(completionWindows.count) \(String(decoding: encoded, as: UTF8.self))")
        #if os(macOS)
        if station == .legPress {
            // Use the original saved selection even when it starts after
            // zero. Compare the complete review and the order of all checks.
            let saved = ClipAnalysisSelection(requestedTime: requested, frameTime: seed.time,
                                              torso: seed.people[chosen.index].torso)
            var expected = review
            expected.processingSeconds = nil
            var sequential = ClipPoseReader(asset: AVURLAsset(url: url), station: station.rawValue, batchSize: 1)
            sequential.parallelStationChecks = false
            var serialSteps = [String]()
            var serial = try await sequential.analyze(selection: saved, duration: duration,
                                                       trace: { serialSteps.append($0) }) { _ in }
            let serialTime = serial.processingSeconds ?? 0
            serial.processingSeconds = nil
            XCTAssertEqual(serial, expected, "读帧加速不能改变腿举的次数、动作画面或中断位置")
            XCTAssertEqual(serialSteps, observedSteps, "须逐帧跟住同一个训练者，保留遮挡和复核顺序")
            print("FITNESS_DECODE_COMPARISON \(name) sequential=\(serialTime) batch=\(review.processingSeconds ?? 0)")
            if name == "legpress-observed" || name == "legpress-opposite" {
                try await compareFrameChecks(name, url: url, station: station, selection: saved, expected: expected)
            }
        } else {
            XCTAssertGreaterThan(reader.batchSize, 1, "对比测试必须实际使用批量读帧")
            XCTAssertTrue(reader.streamFrames)
            var buffered = ClipPoseReader(asset: asset, station: station.rawValue, streamFrames: false)
            buffered.parallelStationChecks = false
            buffered.parallelTracking = false
            var bufferedSteps = [String]()
            var fullBatch = try await buffered.analyze(seed: seed, index: chosen.index, duration: duration,
                                                       trace: { bufferedSteps.append($0) }) { _ in }
            var streamed = review
            let bufferedTime = fullBatch.processingSeconds ?? 0, streamTime = streamed.processingSeconds ?? 0
            streamed.processingSeconds = nil
            fullBatch.processingSeconds = nil
            XCTAssertEqual(fullBatch, streamed, "逐帧交付不得改变动作报告、遮挡和断帧位置")
            XCTAssertEqual(bufferedSteps, observedSteps, "逐帧交付不得改变选定训练者或画面时间")
            print("FITNESS_STREAM_COMPARISON \(name) buffered=\(bufferedTime) streaming=\(streamTime)")
            var sequential = ClipPoseReader(asset: asset, station: station.rawValue, batchSize: 1)
            sequential.parallelStationChecks = false
            sequential.parallelTracking = false
            var trace = [String]()
            var baseline = try await sequential.analyze(seed: seed, index: chosen.index, duration: duration,
                                                       trace: { trace.append($0) }) { _ in }
            var batched = review
            let serialSeconds = baseline.processingSeconds ?? 0, batchSeconds = batched.processingSeconds ?? 0
            batched.processingSeconds = nil
            baseline.processingSeconds = nil
            XCTAssertEqual(batched, baseline, "批量读帧须保留完整动作报告和跟踪中断位置")
            XCTAssertEqual(trace, observedSteps, "两种读帧方式须跟踪同一帧中的同一训练者")
            print("FITNESS_DECODE_COMPARISON \(name) sequential=\(serialSeconds) batch=\(batchSeconds)")
            if ["squat-observed", "pushup-observed", "bench-observed", "pulldown-observed"].contains(name) {
                let selection = ClipAnalysisSelection(requestedTime: 0, frameTime: seed.time,
                                                      torso: seed.people[chosen.index].torso)
                try await compareFrameChecks(name, url: url, station: station, selection: selection, expected: batched)
            }
        }
        #endif
        if allowExplicitReview {
            var windows = completionWindows[...]
            for time in review.completions {
                let match = try XCTUnwrap(windows.firstIndex { $0.contains(time) }, "未经人工对应的回位：\(time)")
                windows = windows.suffix(from: windows.index(after: match))
            }
            if review.completions.count != completionWindows.count {
                XCTAssertTrue(review.interrupted || !review.hasUsableCoverage || review.needsCoverageReview,
                              "部分计数必须在用户看到的报告中明确要求复核")
            }
            return
        }
        if station == .legPress && interruptedAt == nil {
            XCTAssertFalse(review.needsCoverageReview, "可用侧拍应覆盖整次往返")
            XCTAssertNil(review.stopReason)
            XCTAssertGreaterThan(review.end, duration - 0.3)
        }
        if let expectedStop { XCTAssertEqual(review.stopReason, expectedStop) }
        XCTAssertTrue(review.hasUsableCoverage)
        XCTAssertEqual(review.interrupted, interruptedAt != nil)
        if let interruptedAt { XCTAssertTrue(interruptedAt.contains(review.end), "中断位置不在遮挡区间内：\(review.end)") }
        XCTAssertEqual(review.completions.count, completionWindows.count)
        for (time, window) in zip(review.completions, completionWindows) {
            XCTAssertTrue(window.contains(time), "回位时间 \(time) 不在人工核对区间 \(window)")
        }
        #if os(macOS)
        if name == "squat-crossing" {
            // The obstruction clears after 6.375 s. The 8 s clip ends before
            // another full squat, so reconnecting must not add a repetition.
            try await checkSquatReselection(review, reader: reader, duration: duration,
                                            target: target, finalReturn: nil)
        }
        #endif
    }

    #if os(macOS)
    private func checkSquatReselection(_ before: MotionReview, reader: ClipPoseReader, duration: Double,
                                       target: CGPoint, finalReturn: ClosedRange<Double>?) async throws {
        XCTAssertTrue(before.canResumeTracking)
        XCTAssertEqual(before.completions.count, 1)
        let stop = try XCTUnwrap(before.stopReason)
        let restart = 6.5
        XCTAssertGreaterThanOrEqual(restart, before.nextTrackingStart)
        let frame = try await reader.frame(restart)
        let people = frame.association
        let candidates = people.previewOrder.filter { index in
            let center = people.torsos[index].center
            return people.isDistinct(index) && hypot(center.x - target.x, center.y - target.y) < 0.24
        }
        XCTAssertEqual(candidates.count, 1, "遮挡消失后应能明确点选原训练者")
        let index = try XCTUnwrap(candidates.first)
        let selection = ClipAnalysisSelection(requestedTime: restart, frameTime: frame.time,
                                              torso: people.torsos[index], requestedEnd: before.requestedEnd,
                                              resumeAfter: before.end)
        let restored = try JSONDecoder().decode(ClipAnalysisSelection.self, from: JSONEncoder().encode(selection))
        XCTAssertTrue(before.acceptsContinuation(restored))
        let tail = try await reader.analyze(selection: restored, duration: duration) { _ in }
        XCTAssertFalse(tail.interrupted)
        XCTAssertEqual(tail.start, frame.time)
        XCTAssertGreaterThan(tail.end, (before.requestedEnd ?? duration) - 0.3)
        XCTAssertLessThan(tail.end, before.requestedEnd ?? duration)
        if let finalReturn {
            XCTAssertEqual(tail.completions.count, 1)
            XCTAssertTrue(finalReturn.contains(try XCTUnwrap(tail.completions.first)))
        } else {
            XCTAssertTrue(tail.completions.isEmpty, "重新点选不能补记遮挡期间的回位")
        }

        let merged = try XCTUnwrap(before.continuing(with: tail, selection: restored))
        XCTAssertEqual(merged.start, before.start)
        XCTAssertEqual(merged.end, tail.end)
        XCTAssertEqual(merged.requestedStart, before.requestedStart)
        XCTAssertEqual(merged.requestedEnd, before.requestedEnd)
        XCTAssertEqual(merged.completions, before.completions + tail.completions)
        XCTAssertFalse(merged.interrupted)
        XCTAssertTrue(merged.hasTrackingGaps)
        XCTAssertTrue(merged.needsCoverageReview, "接续完成后，跳过的时段仍需用户核对")
        let gaps = try XCTUnwrap(merged.skippedRanges)
        XCTAssertEqual(gaps.count, 1)
        let gap = try XCTUnwrap(gaps.first)
        XCTAssertEqual(gap.start, before.end)
        XCTAssertEqual(gap.end, tail.start)
        XCTAssertEqual(gap.reason, stop)
        let cycles = try XCTUnwrap(merged.cycles)
        XCTAssertEqual(cycles.map(\.end), merged.completions)
        XCTAssertTrue(cycles.allSatisfy { $0.end <= gap.start || $0.start >= gap.end },
                      "不得把中断前的下蹲和重新选人后的站起拼成一次")
        XCTAssertNil(merged.comparableTempo(confirmed: merged.completions.count),
                     "即使核对了可见次数，也不能跨越遮挡比较整组节奏")
        print("FITNESS_RESELECTED_SQUAT gap=\(gap.start)...\(gap.end) returns=\(merged.completions)")
    }
    #endif
}

/// Force a foreground interruption between real decoded frames, then resume
/// only after the analysis task is actually waiting at the frame boundary.
@MainActor
private final class MidSetPause {
    let activity = AnalysisActivity()
    private(set) var didReachCheckpoint = false

    func observe(_ fraction: Double) {
        guard fraction >= 0.35, activity.interruptions == 0 else { return }
        activity.pause()
        Task { @MainActor in
            defer { activity.resume() }
            for _ in 0..<250 {
                if activity.hasWaiter {
                    didReachCheckpoint = true
                    return
                }
                try? await Task.sleep(for: .milliseconds(10))
            }
        }
    }
}
