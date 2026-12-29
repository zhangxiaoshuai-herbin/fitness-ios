import XCTest
import Vision
import AVFoundation
#if os(macOS)
import CoreImage
#endif
#if os(iOS)
@testable import Fitness
#endif

final class LiveRepCoachTests: XCTestCase {
    func testPhotoMatchCoachRequiresCurrentSubjectAndNoBystander() throws {
        var frame = try setup(0)
        let ref = try XCTUnwrap(TrainingAppearance(frame: frame, person: 0))
        var coach = LiveRepCoach(reference: ref, station: .rack)
        XCTAssertNil(coach.consume(frame))
        frame = try setup(0.125)
        XCTAssertEqual(coach.consume(frame), .matched)
        let pair = PoseFrame(image: frame.image, people: frame.people + frame.people, time: 0.25)
        XCTAssertEqual(coach.consume(pair), .lost)
        XCTAssertNil(coach.consume(try setup(0.375)))
        XCTAssertNil(coach.consume(try setup(0.5)))
        XCTAssertTrue(coach.stopped)
    }

    func testSameOutfitCannotMoveToTheNextLaneBeforeOrAfterVoiceStarts() throws {
        let first = try setup(0)
        let ref = try XCTUnwrap(TrainingAppearance(frame: first, person: 0))
        for dx in [-0.09, 0.09] {
            for phase in ["pending", "missing", "confirmed"] {
                var coach = LiveRepCoach(reference: ref, station: .rack)
                XCTAssertNil(coach.consume(first))
                var time = 0.125
                if phase == "missing" {
                    XCTAssertNil(coach.consume(PoseFrame(image: first.image, people: [], time: time)))
                    time += 0.125
                } else if phase == "confirmed" {
                    XCTAssertEqual(coach.consume(try setup(time)), .matched)
                    time += 0.125
                }
                let other = try setup(time, offset: dx)
                // Both outfit matching and the ordinary reach gate still pass.
                XCTAssertEqual(ref.match(in: other), 0)
                XCTAssertEqual(first.people[0].torso.uniqueMatch(in: other.association.torsos), 0)
                XCTAssertEqual(coach.consume(other), .lost, phase)
                XCTAssertTrue(coach.stopped)
                XCTAssertNil(coach.consume(try setup(time + 0.125, offset: dx)))
                XCTAssertNil(coach.consume(try setup(time + 0.25)))
                XCTAssertNil(coach.consume(try setup(time + 0.375)))
            }
        }
    }

    func testNearbyStartAndFreshRecordingCanUseTheirOwnPositions() throws {
        let ref = try XCTUnwrap(TrainingAppearance(frame: setup(0), person: 0))
        for dx in [-0.20, 0.0, 0.20] {
            var coach = LiveRepCoach(reference: ref, station: .airSquat)
            XCTAssertNil(coach.consume(try setup(0, offset: dx)))
            XCTAssertEqual(coach.consume(try setup(0.125, offset: dx + 0.012)), .matched)
            XCTAssertFalse(coach.stopped)
        }
    }

    private func setup(_ t: Double, offset: CGFloat = 0) throws -> PoseFrame {
        let ctx = try XCTUnwrap(CGContext(data: nil, width: 400, height: 600, bitsPerComponent: 8, bytesPerRow: 0,
                                           space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        ctx.setFillColor(red: 0.15, green: 0.4, blue: 0.8, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 600))
        ctx.setFillColor(red: 0.1, green: 0.1, blue: 0.12, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 378))
        let image = try XCTUnwrap(ctx.makeImage())
        let names: [VNHumanBodyPoseObservation.JointName] = [
            .leftShoulder, .leftHip, .leftKnee, .leftAnkle, .rightShoulder, .rightHip, .rightKnee, .rightAnkle
        ]
        var joints: [VNHumanBodyPoseObservation.JointName: PosePerson.Joint] = [:]
        for (i, name) in names.enumerated() {
            let p = CGPoint(x: offset + (i < 4 ? 0.45 : 0.55), y: 0.85 - 0.22 * CGFloat(i % 4))
            joints[name] = .init(location: p, confidence: 0.97)
        }
        let subject = PosePerson(joints: joints, torso: .init(center: CGPoint(x: offset + 0.5, y: 0.74), span: 0.22),
                                 box: CGRect(x: offset + 0.4, y: 0.5, width: 0.2, height: 0.4))
        return PoseFrame(image: image, people: [subject], time: t)
    }

    func testLostStartAndLongGapCannotReuseTheFirstOutfitMatch() throws {
        let start = try setup(0)
        let ref = try XCTUnwrap(TrainingAppearance(frame: start, person: 0))
        var coach = LiveRepCoach(reference: ref, station: .airSquat)
        XCTAssertNil(coach.consume(start))
        let blank = PoseFrame(image: start.image, people: [], time: 0.125)
        XCTAssertNil(coach.consume(blank))
        XCTAssertNil(coach.consume(try setup(0.25)))
        XCTAssertEqual(coach.consume(try setup(0.375)), .matched)
        XCTAssertEqual(coach.consume(try setup(0.875)), .lost)
        XCTAssertNil(coach.consume(try setup(1.0)))
    }

    func testSideViewIssueOnlyAfterBilateralReturn() {
        let angles = [173.0, 138, 117, 102, 96, 90, 87, 88, 112, 128, 142, 163]
        var tracker = LiveCoachSegment(pushup: false)
        let names: [VNHumanBodyPoseObservation.JointName] = [
            .leftShoulder, .leftHip, .leftAnkle, .rightShoulder, .rightHip, .rightAnkle
        ]
        for (i, angle) in angles.enumerated() {
            let up = i >= 8 ? 38.0 : 0.0
            let rise = i >= 8 ? 8.0 : 0.0
            let dx = sqrt(20000 - pow(100 - up + rise, 2))
            let p = [CGPoint(x: 300 - dx, y: 200 - rise), CGPoint(x: 300, y: 300 - up), CGPoint(x: 260, y: 440)]
            var joints: [VNHumanBodyPoseObservation.JointName: PosePerson.Joint] = [:]
            for (j, name) in names.enumerated() {
                let pt = p[j % 3]
                joints[name] = .init(location: CGPoint(x: pt.x / 640, y: 1 - pt.y / 480), confidence: 0.99)
            }
            let subject = PosePerson(joints: joints, torso: .init(center: .zero, span: 0.3), box: .zero)
            let limb = LimbSample(angle: angle, score: 0.98, points: [CGPoint(x: 0.3, y: 0.6),
                CGPoint(x: 0.2, y: 0.7), CGPoint(x: 0.35, y: 0.9)])
            let event = tracker.add(subject, width: 640, height: 480, time: Double(i) / 8, left: limb, right: limb)
            if i == angles.count - 1 { XCTAssertEqual(event, .returned(.hipsFirst)) }
            else { XCTAssertNil(event) }
        }
    }

    func testLatestReturnReplacesOrCancelsQueuedAdvice() {
        for mode in [LiveVoicePolicy.Mode.full, .rest] {
            var voice = LiveVoicePolicy(station: .pushup, mode: mode)
            _ = voice.handle(.matched, sampled: 0, now: 0.1)
            XCTAssertNil(voice.handle(.returned(.hipsLow), sampled: 1, now: 1.1))
            var corrected = voice
            XCTAssertNil(corrected.handle(.returned(nil), sampled: 2, now: 2.1))
            XCTAssertNil(corrected.finish())
            XCTAssertNil(voice.handle(.returned(.hipsHigh), sampled: 2, now: 2.1))
            XCTAssertTrue(voice.finish()?.contains("偏高") == true)
            XCTAssertNil(voice.finish())
        }
        var repeated = LiveVoicePolicy(station: .pushup, mode: .full)
        _ = repeated.handle(.matched, sampled: 0, now: 0)
        XCTAssertNotNil(repeated.handle(.returned(.hipsHigh), sampled: 5, now: 5))
        XCTAssertNil(repeated.handle(.returned(.hipsLow), sampled: 6, now: 6))
        XCTAssertNil(repeated.handle(.returned(.hipsHigh), sampled: 7, now: 7))
        XCTAssertNil(repeated.finish())
    }

    func testCameraSamplingDoesNotInventAnEarlyReturn() throws {
        let subject = try XCTUnwrap(setup(0).people.first)
        let angles: [Double] = [175, 140, 104, 92, 90, 110, 125, 146, 170]
        for scenario in ["both", "one", "singleDip", "pushup", "missing", "gap"] {
            var segment = LiveCoachSegment(pushup: scenario == "pushup")
            for (i, angle) in angles.enumerated() {
                let a = scenario == "singleDip" && [2, 4, 5].contains(i) ? 130 : angle
                let left = LimbSample(angle: a, score: 0.98)
                let right: LimbSample? = scenario == "missing" && i >= 6 ? nil :
                    LimbSample(angle: scenario == "one" ? 172 : a, score: 0.98)
                let t = Double(i) / 8 + (scenario == "gap" && i >= 6 ? 0.35 : 0)
                let event = segment.add(subject, width: 400, height: 600, time: t, left: left, right: right)
                if i < angles.count - 1 { XCTAssertNil(event) }
                if scenario == "both" && i == angles.count - 1 {
                    guard case .returned(_)? = event else { return XCTFail("Expected a complete return") }
                }
            }
        }
        let ref = try XCTUnwrap(TrainingAppearance(frame: setup(0), person: 0))
        var coach = LiveRepCoach(reference: ref, station: .rack)
        XCTAssertFalse(coach.shouldSample(at: .nan, after: 0))
        XCTAssertFalse(coach.shouldSample(at: 2.0 / 24, after: 0))
        XCTAssertTrue(coach.shouldSample(at: 3.0 / 24, after: 0))
        XCTAssertEqual(coach.lose(), .lost)
        XCTAssertFalse(coach.shouldSample(at: 1, after: 0))
    }

    func testPreviousIssueAtStartCooldownAndNoLateSpeech() {
        var policy = LiveVoicePolicy(station: .rack, mode: .full, previous: .hipsFirst)
        XCTAssertNil(policy.handle(.returned(.hipsFirst), sampled: 0, now: 0.1))
        XCTAssertTrue(policy.handle(.matched, sampled: 1, now: 1.15)?.contains("上组") == true)
        XCTAssertNil(policy.handle(.returned(.hipsFirst), sampled: 2, now: 2.1))
        XCTAssertNotNil(policy.handle(.returned(.hipsFirst), sampled: 6, now: 6.1))
        XCTAssertNil(policy.handle(.returned(.hipsFirst), sampled: 12, now: 12.1))
        XCTAssertNil(policy.finish())
        XCTAssertNil(policy.handle(.matched, sampled: 16, now: 16.1))
    }

    func testRestOnlyLostPersonStaleAndWrongMovement() {
        for end in 0...3 {
            var policy = LiveVoicePolicy(station: .pushup, mode: .rest)
            XCTAssertNil(policy.handle(.matched, sampled: 0, now: 0.1))
            XCTAssertNil(policy.handle(.returned(end == 3 ? .hipsFirst : .hipsLow), sampled: 2, now: 2.2))
            if end == 1 { XCTAssertNil(policy.handle(.lost, sampled: 3, now: 3.1)) }
            if end == 2 { XCTAssertNil(policy.handle(.returned(.hipsLow), sampled: 3, now: 3.6)) }
            XCTAssertEqual(policy.finish() != nil, end == 0)
            XCTAssertNil(policy.finish())
        }
    }

    #if os(macOS)
    // Use the same independent first-second reference for both replays.
    // An introductory frame may not contain a usable solo training portrait.
    private func fixtureReference(_ reader: ClipPoseReader) async throws -> TrainingAppearance {
        for time in [0.0, 0.25, 0.5, 0.75, 1] {
            let photo = try await reader.frame(time)
            if photo.people.count == 1, let usable = TrainingAppearance(frame: photo, person: 0) {
                print("FITNESS_REFERENCE requested=\(time) actual=\(photo.time)")
                return usable
            }
        }
        return try XCTUnwrap(nil as TrainingAppearance?, "No solo training portrait in first second")
    }

    // Compare the camera gate to the 95 ms baseline at each start phase.
    // Each pair sees the same pixels and presentation timestamps.
    func testCameraCadenceAcrossStartingFrames() async throws {
        for name in ["squat-observed", "squat-crossing"] {
            let url = try XCTUnwrap(Bundle(for: LiveRepCoachTests.self).url(forResource: name, withExtension: "mp4"))
            let asset = AVURLAsset(url: url)
            let reader = ClipPoseReader(asset: asset, station: GymStation.rack.rawValue)
            let duration = try await asset.load(.duration).seconds
            let ref = try await fixtureReference(reader)
            var coaches = (0..<6).map { _ in LiveRepCoach(reference: ref, station: .rack) }
            var last = Array(repeating: -1.0, count: 6)
            var counts = Array(repeating: 0, count: 6)
            var sampledFrames = Array(repeating: [Int](), count: 6)
            var matched = Array(repeating: false, count: 6)
            var returns = Array(repeating: [Double](), count: 6)
            var lost = Array<Double?>(repeating: nil, count: 6)
            // Decode in presentation order like AVCapture. Exact seeks between
            // two frames can fail on assets with a fractional edit offset.
            let tracks = try await asset.loadTracks(withMediaType: .video)
            let track = try XCTUnwrap(tracks.first)
            let decoder = try AVAssetReader(asset: asset)
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ])
            guard decoder.canAdd(output) else { return XCTFail("No video output for \(name)") }
            decoder.add(output)
            guard decoder.startReading() else { return XCTFail("Cannot start decoding \(name)") }
            defer { decoder.cancelReading() }
            let context = CIContext(options: [.cacheIntermediates: false])
            var previous = -1.0
            var index = 0
            while let sample = output.copyNextSampleBuffer() {
                let time = CMSampleBufferGetPresentationTimeStamp(sample).seconds
                guard time > previous else { XCTFail("Nonmonotonic source frame at \(time)"); return }
                previous = time
                defer { index += 1 }
                if lost.allSatisfy({ $0 != nil }) { continue }
                let frame = try autoreleasepool { () throws -> PoseFrame in
                    let buffer = try XCTUnwrap(CMSampleBufferGetImageBuffer(sample))
                    let input = CIImage(cvPixelBuffer: buffer)
                    let image = try XCTUnwrap(context.createCGImage(input, from: input.extent.integral,
                        format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB(), deferred: false))
                    let pose = try ClipPoseReader.trainingPortrait(image)
                    return PoseFrame(image: image, people: pose.people, time: time)
                }
                for i in coaches.indices where lost[i] == nil {
                    guard index >= i % 3 else { continue }
                    let normal = time - last[i] >= 0.095
                    guard (i < 3 ? normal : coaches[i].shouldSample(at: time, after: last[i])) else { continue }
                    sampledFrames[i].append(index)
                    last[i] = time
                    counts[i] += 1
                    guard let event = coaches[i].consume(frame) else { continue }
                    switch event {
                    case .matched: matched[i] = true
                    case .lost: lost[i] = time
                    case .returned(let issue):
                        XCTAssertNil(issue, "\(name) \(i) \(time)")
                        returns[i].append(time)
                    }
                }
            }
            XCTAssertEqual(decoder.status, .completed, "\(name) \(String(describing: decoder.error))")
            XCTAssertEqual(index, Int((duration * 24).rounded()), name)
            for i in coaches.indices {
                let label = "\(name) slot=\(i) samples=\(counts[i]) lost=\(lost[i] ?? -1) reps=\(returns[i])"
                print("FITNESS_CADENCE \(label)")
                if i >= 3 {
                    XCTAssertEqual(sampledFrames[i], sampledFrames[i-3], label)
                    XCTAssertEqual(returns[i], returns[i-3], label)
                    XCTAssertEqual(lost[i], lost[i-3], label)
                }
                XCTAssertTrue(matched[i], label)
                if name == "squat-observed" {
                    XCTAssertEqual(counts[i], 80, label)
                    XCTAssertNil(lost[i], label)
                    XCTAssertEqual(returns[i].count, 3, label)
                    for (time, expected) in zip(returns[i], [3.25, 6.25, 9.25]) {
                        XCTAssertEqual(time, expected, accuracy: 0.5, label)
                    }
                } else {
                    XCTAssertTrue(coaches[i].stopped, label)
                    XCTAssertTrue((3.625...4.75).contains(lost[i] ?? -1), label)
                    XCTAssertEqual(returns[i].count, 1, label)
                    XCTAssertTrue(returns[i].allSatisfy { $0 < 3.625 }, label)
                }
            }
        }
    }

    func testRecordedSquatAndCrossingUseTheTrainingPhoto() async throws {
        for name in ["squat-observed", "squat-crossing"] {
            let url = try XCTUnwrap(Bundle(for: LiveRepCoachTests.self).url(forResource: name, withExtension: "mp4"))
            let asset = AVURLAsset(url: url)
            let reader = ClipPoseReader(asset: asset, station: GymStation.rack.rawValue)
            let duration = try await asset.load(.duration).seconds
            let ref = try await fixtureReference(reader)
            var coach = LiveRepCoach(reference: ref, station: .rack)
            var returns: [Double] = []
            var matched = false
            var lost: Double?
            var batch = reader.frameBatch()
            defer { batch.cancel() }
            for n in 0..<Int(duration * 8) {
                let t = Double(n) / 8
                guard let decoded = try await batch.image(at: t, before: duration) else { break }
                let time = decoded.actualTime.seconds
                let frame = try reader.detectPose(image: decoded.image, time: time)
                guard let event = coach.consume(frame) else { continue }
                print("FITNESS_LIVE \(name) time=\(time) event=\(event)")
                switch event {
                case .matched: matched = true
                case .returned(let cue): XCTAssertNil(cue); returns.append(time)
                case .lost: lost = time
                }
            }
            XCTAssertTrue(matched)
            if name == "squat-observed" {
                XCTAssertNil(lost)
                XCTAssertEqual(returns.count, 3)
                for (time, expected) in zip(returns, [3.25, 6.25, 9.25]) {
                    XCTAssertEqual(time, expected, accuracy: 0.5)
                }
            } else {
                XCTAssertTrue((3.625...4.75).contains(try XCTUnwrap(lost)))
                XCTAssertEqual(returns.count, 1)
                XCTAssertTrue(returns.allSatisfy { $0 < 3.625 })
            }
        }
    }
    #endif
}
