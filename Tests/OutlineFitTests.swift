import XCTest
@testable import Fitness

final class OutlineFitTests: XCTestCase {
    private let width = 180, height = 320, rowBytes = 192

    private func silhouette(_ lines: [[CGPoint]], xOffset: Int = 0) -> [UInt8] {
        var bytes = [UInt8](repeating: 32, count: rowBytes*height)
        for line in lines {
            for (a,b) in zip(line,line.dropFirst()) {
                for k in 0...500 {
                    let t = Double(k)/500
                    let x = Int(((a.x+(b.x-a.x)*t)*Double(width-1)).rounded()) + xOffset
                    let y = Int(((a.y+(b.y-a.y)*t)*Double(height-1)).rounded())
                    for px in x-1...x+1 where (0..<width).contains(px) {
                        for py in y-1...y+1 where (0..<height).contains(py) { bytes[py*rowBytes+px] = 215 }
                    }
                }
            }
        }
        return bytes
    }

    private func fit(_ pixels: [UInt8], _ station: GymStation) -> OutlineFit {
        pixels.withUnsafeBufferPointer {
            OutlineFit.measure(lines: station.outline, luma: $0, width: width, height: height, stride: rowBytes)
        }
    }

    func testDetectsAllGuidesAndRejectsAmbiguity() {
        for station in GymStation.allCases where station != .airSquat {
            let found = recognize(silhouette(station.outline))
            XCTAssertEqual(found.station, station, station.rawValue)
        }
        XCTAssertNil(recognize(silhouette([])).station)
        let both = recognize(silhouette(GymStation.bench.outline + GymStation.rack.outline))
        XCTAssertTrue(both.ambiguous)
        XCTAssertNil(both.station)
    }

    private func recognize(_ pixels: [UInt8]) -> EquipmentMatch {
        pixels.withUnsafeBufferPointer {
            EquipmentMatch.detect(expected: .rack, luma: $0, width: width, height: height, stride: rowBytes)
        }
    }

    func testAutomaticGuideNeedsTheSameEquipmentAndRespectsFullBodyChoice() {
        func frame(_ lines: [[CGPoint]]) -> EquipmentFrame {
            let match = silhouette(lines).withUnsafeBufferPointer {
                EquipmentMatch.detect(expected: nil, luma: $0, width: width, height: height, stride: rowBytes)
            }
            return EquipmentFrame(match: match, width: width, height: height, adjustment: nil)
        }
        var scan = EquipmentHold()
        let both = frame(GymStation.rack.outline + GymStation.bench.outline)
        for guide in GymStation.allCases where guide != .airSquat {
            let good = frame(guide.outline)
            XCTAssertNil(scan.discover(good, at: 1, confirmedBody: false))
            XCTAssertNil(scan.discover(good, at: 1.3, confirmedBody: false))
            XCTAssertNil(scan.discover(both, at: 1.6, confirmedBody: false))
            XCTAssertNil(scan.discover(good, at: 1.9, confirmedBody: false))
            XCTAssertNil(scan.discover(good, at: 2.2, confirmedBody: false))
            XCTAssertNil(scan.discover(good, at: 2.5, confirmedBody: true))
            XCTAssertNil(scan.discover(good, at: 2.8, confirmedBody: false))
            XCTAssertNil(scan.discover(good, at: 3.1, confirmedBody: false))
            XCTAssertEqual(scan.discover(good, at: 3.4, confirmedBody: false), guide)
            XCTAssertNil(scan.discover(nil, at: 3.7, confirmedBody: false))
        }
    }

    private func scan(_ lines: [[CGPoint]]) -> EquipmentFrame {
        let match = silhouette(lines).withUnsafeBufferPointer {
            EquipmentMatch.detect(expected: nil, luma: $0, width: width, height: height, stride: rowBytes)
        }
        return EquipmentFrame(match: match, width: width, height: height, adjustment: nil)
    }

    private func moved(_ guide: GymStation, x: Double = 0, y: Double = 0, scale: Double = 1) -> [[CGPoint]] {
        guide.outline.map { line in line.map { point in
            CGPoint(x: (point.x - 0.5) * scale + 0.5 + x, y: (point.y - 0.5) * scale + 0.5 + y)
        } }
    }

    func testOppositeStationViewSwitchesWithoutReusingThePreviousTripod() {
        for guide in [GymStation.bench, .cable, .legPress] {
            let lines = guide.lines(mirrored: true)
            let left = scan(guide.outline), right = scan(lines)
            XCTAssertEqual(right.match.station, guide)
            XCTAssertTrue(right.match.mirrored)
            XCTAssertFalse(left.match.mirrored)
            var hints = EquipmentHintHold()
            var hold = EquipmentHold()
            for n in 0..<6 {
                let frame = n % 2 == 0 ? left : right, t = Double(n) / 4
                XCTAssertNil(hints.update(frame, at: t, now: t, confirmedBody: false))
                XCTAssertNil(hold.discover(frame, at: t, confirmedBody: false))
            }
            XCTAssertEqual(hints.update(right, at: 1.5, now: 1.5, confirmedBody: false)?.mirrored, true)
            XCTAssertNil(hold.discover(right, at: 1.5, confirmedBody: false))
            XCTAssertEqual(hold.discover(right, at: 1.75, confirmedBody: false), guide)
            func check(_ frame: EquipmentFrame, _ t: Double, _ resumed: Bool) -> Bool {
                hold.check(frame.match, for: guide, width: width, height: height, now: t, resumed: resumed)
            }
            XCTAssertTrue(check(right, 30, true))
            XCTAssertTrue(hold.reused && hold.mirrored)
            XCTAssertFalse(check(left, 60, true))
            XCTAssertFalse(hold.reused)
            XCTAssertFalse(check(left, 60.25, false))
            XCTAssertTrue(check(left, 60.5, false))
            XCTAssertFalse(hold.reused || hold.mirrored)
            let conflict = scan(guide.outline + lines)
            XCTAssertTrue(conflict.match.ambiguous, guide.rawValue)
            XCTAssertFalse(check(conflict, 75, true))
        }
    }

    func testMirrorDirectionsUseScreenCoordinatesAndEveryRequiredRail() {
        for guide in [GymStation.bench, .cable, .legPress] {
            let lines = guide.lines(mirrored: true)
            let segments = lines.flatMap { line in zip(line, line.dropFirst()).map { [$0.0, $0.1] } }
            func detect(_ paths: [[CGPoint]]) -> EquipmentMatch {
                silhouette(paths).withUnsafeBufferPointer {
                    EquipmentMatch.detect(expected: guide, luma: $0, width: width, height: height, stride: rowBytes)
                }
            }
            XCTAssertEqual(detect(lines).station, guide)
            XCTAssertTrue(detect(lines).mirrored)
            for edge in guide.requiredEdges {
                var partial = segments
                partial.remove(at: edge.index)
                let missing = detect(partial)
                XCTAssertNotEqual(missing.station, guide, "\(guide) \(edge.name)")
                XCTAssertTrue(missing.mirrored, "\(guide) \(edge.name)")
                let name = guide == .bench && edge.index == 4 ? "右侧支脚" :
                    guide == .bench && edge.index == 5 ? "左侧支脚" : edge.name
                XCTAssertEqual(missing.missingEdge, name, guide.rawValue)
            }
            for displacement in [-0.08, 0.08] {
                let shifted = lines.map { $0.map { CGPoint(x: $0.x + displacement, y: $0.y) } }
                let label = "\(guide) \(displacement)"
                for match in [scan(shifted).match, detect(shifted)] {
                    XCTAssertNil(match.station, label)
                    XCTAssertEqual(match.hint?.station, guide, label)
                    XCTAssertEqual(match.hint?.mirrored, true, label)
                    XCTAssertTrue(match.hint?.text.contains(displacement > 0 ? "向右" : "向左") == true, label)
                }
            }
        }
    }

    func testDisplacedEquipmentOffersADirectionWithoutApprovingCapture() {
        for station in GymStation.allCases where station != .airSquat {
            for sign in [-1.0, 1.0] {
                let vertical = station == .pushup
                let lines = vertical ? moved(station, y: sign * 0.08) : moved(station, x: sign * 0.08)
                let frame = scan(lines)
                let label = "\(station) \(sign)"
                let instruction = vertical ? (sign > 0 ? "降低" : "升高") : (sign > 0 ? "向右" : "向左")
                XCTAssertEqual(frame.match.hint?.station, station, label)
                XCTAssertTrue(frame.match.hint?.text.contains(instruction) == true, label)
                XCTAssertNil(frame.match.station, label)
                var gate = EquipmentHold()
                for n in 0..<5 {
                    XCTAssertNil(gate.discover(frame, at: Double(n) * 0.25, confirmedBody: false), label)
                }
                let aligned = scan(station.outline)
                XCTAssertNil(aligned.match.hint)
                XCTAssertNil(gate.discover(aligned, at: 1.25, confirmedBody: false))
                XCTAssertNil(gate.discover(aligned, at: 1.5, confirmedBody: false))
                XCTAssertEqual(gate.discover(aligned, at: 1.75, confirmedBody: false), station)
            }
        }
        XCTAssertTrue(scan(moved(.rack, scale: 0.84)).match.hint?.text.contains("往前") == true)
        XCTAssertTrue(scan(moved(.rack, scale: 1.16)).match.hint?.text.contains("往后") == true)
    }

    func testNoDirectionForBlankCompetingOrMissingRails() {
        XCTAssertNil(scan([]).match.hint)
        XCTAssertNil(scan(GymStation.rack.outline + GymStation.bench.outline).match.hint)
        XCTAssertNil(scan(moved(.rack, x: -0.08) + moved(.bench, x: 0.08)).match.hint)
        var hidden = moved(.rack, x: 0.08)
        hidden[0].removeLast()
        XCTAssertNil(scan(hidden).match.hint)
    }

    func testHintNeedsConsistentNewPixelsAndYieldsToFullBodyAndAlignment() {
        var hold = EquipmentHintHold()
        let rack = scan(moved(.rack, x: 0.08))
        let reverse = scan(moved(.rack, x: -0.08))
        func observe(_ frame: EquipmentFrame?, _ time: Double, delay: Double = 0, confirmed: Bool = false) -> EquipmentHint? {
            hold.update(frame, at: time, now: time + delay, confirmedBody: confirmed)
        }
        XCTAssertNil(observe(rack, 0))
        XCTAssertNil(observe(reverse, 0.25))
        XCTAssertNil(observe(rack, 0.5))
        XCTAssertNotNil(observe(rack, 0.75))
        XCTAssertNil(observe(rack, 1, confirmed: true))
        XCTAssertNil(observe(rack, 1.25))
        XCTAssertNil(observe(rack, 1.5, delay: 0.5))
        XCTAssertNil(observe(rack, 2))
        XCTAssertNil(observe(rack, 3))
        XCTAssertNotNil(observe(rack, 3.25))
        let centering = observe(scan(GymStation.rack.outline), 3.5)
        XCTAssertEqual(centering?.station, .rack)
        XCTAssertEqual(centering?.text, "保持手机不动")
        XCTAssertNil(observe(rack, 3.75))
        XCTAssertNil(observe(nil, 4))
        XCTAssertNil(observe(rack, 4.25))
        let differentSize = EquipmentFrame(match: rack.match, width: 720, height: 1280, adjustment: nil)
        XCTAssertNil(observe(differentSize, 4.5))
        XCTAssertNotNil(observe(differentSize, 4.75))
        XCTAssertNil(observe(scan(GymStation.rack.outline + GymStation.bench.outline), 5))
        XCTAssertNil(observe(rack, 5.25))
    }

    func testAutomaticCameraCanLeaveRackButPlanNeverChangesItsGuide() {
        let rack = scan(GymStation.rack.outline)
        let bench = scan(GymStation.bench.outline)
        let tower = scan(GymStation.cable.outline)
        let both = scan(GymStation.rack.outline + GymStation.bench.outline)
        var rescan = EquipmentRescan()
        func observe(_ frame: EquipmentFrame, _ t: Double, auto: Bool = true, delay: Double = 0) -> Bool {
            rescan.needsSearch(frame, for: .rack, automatic: auto, at: t, now: t + delay)
        }
        for n in 0...5 { XCTAssertFalse(observe(bench, Double(n) * 0.3, auto: false)) }
        XCTAssertFalse(observe(bench, 2))
        XCTAssertFalse(observe(rack, 2.3))
        XCTAssertFalse(observe(bench, 2.6))
        XCTAssertFalse(observe(both, 2.9))
        XCTAssertFalse(observe(bench, 3.2))
        XCTAssertFalse(observe(tower, 3.5))
        XCTAssertFalse(observe(tower, 3.5))
        XCTAssertFalse(observe(tower, 4.3))
        XCTAssertFalse(observe(tower, 4.6, delay: 0.5))
        XCTAssertFalse(observe(tower, 5.2))
        let resized = EquipmentFrame(match: tower.match, width: 360, height: 640, adjustment: nil)
        XCTAssertFalse(observe(resized, 5.5))
        XCTAssertFalse(observe(bench, 5.8))
        XCTAssertTrue(observe(bench, 6.1))
        var next = EquipmentHold()
        XCTAssertNil(next.discover(bench, at: 6.4, confirmedBody: false))
        XCTAssertNil(next.discover(bench, at: 6.7, confirmedBody: false))
        XCTAssertEqual(next.discover(bench, at: 7, confirmedBody: false), .bench)
        XCTAssertTrue(next.check(bench.match, for: .bench, width: width, height: height, now: 7.3))
        XCTAssertFalse(next.reused)
        XCTAssertTrue(next.check(bench.match, for: .bench, width: width, height: height, now: 85, resumed: true))
        XCTAssertTrue(next.reused)
        XCTAssertFalse(next.check(tower.match, for: .bench, width: width, height: height, now: 90, resumed: true))
        XCTAssertFalse(next.reused)
    }

    func testBriefObstructionAndActiveCorrectionsDoNotDiscardTheGuide() {
        var rescan = EquipmentRescan()
        let blank = scan([])
        var rails = GymStation.rack.outline
        rails[0].removeLast()
        let partial = recognize(silhouette(rails))
        let covered = EquipmentFrame(match: partial, width: width, height: height, adjustment: "右立柱没对上")
        func lost(_ frame: EquipmentFrame, _ n: Int) -> Bool {
            let time = Double(n) * 0.25
            return rescan.needsSearch(frame, for: .rack, automatic: true, at: time, now: time)
        }
        for n in 0...2 { XCTAssertFalse(lost(blank, n)) }
        for n in 3...8 { XCTAssertFalse(lost(covered, n)) }
        for n in 9...11 { XCTAssertFalse(lost(blank, n)) }
        XCTAssertTrue(lost(blank, 12))
    }

    func testDiscoveredGuideMustMatchAgainBeforeRecording() {
        let rack = scan(GymStation.rack.outline)
        for gap in [0.3, 1.0] {
            var hold = EquipmentHold()
            for t in [1.0, 1.3, 1.6] { _ = hold.discover(rack, at: t, confirmedBody: false) }
            var changed = hold
            XCTAssertFalse(changed.check(rack.match, for: .rack, width: 720, height: 1280, now: 1.6 + gap))
            XCTAssertEqual(hold.check(rack.match, for: .rack, width: width, height: height, now: 1.6 + gap), gap < 0.65)
            XCTAssertFalse(hold.reused)
        }
    }

    func testCannotReuseAQueuedImageFromBehindTheReport() {
        var time = EquipmentFrameTime(after: 45)
        XCTAssertNil(time.captureTime(frame: 44.98, clock: 45.1, uptime: 130))
        XCTAssertNil(time.captureTime(frame: 45, clock: 45.1, uptime: 130))
        XCTAssertNil(time.captureTime(frame: 45.1, clock: 45.8, uptime: 130))
        XCTAssertNil(time.captureTime(frame: 46, clock: 45.9, uptime: 130))
        XCTAssertNil(time.captureTime(frame: .nan, clock: 46, uptime: 130))
        XCTAssertEqual(time.captureTime(frame: 46, clock: 46.25, uptime: 130), 129.75)
        XCTAssertNil(time.captureTime(frame: 46, clock: 46.29, uptime: 130.04))
        XCTAssertNil(time.captureTime(frame: 45.99, clock: 46.3, uptime: 130.05))
    }

    func testEveryRequiredRailMustSurviveTheFirstAndRepeatChecks() {
        for guide in GymStation.allCases where guide != .airSquat {
            let segments: [[CGPoint]] = guide.outline.flatMap { line in
                zip(line, line.dropFirst()).map { [$0.0, $0.1] }
            }
            func detect(_ lines: [[CGPoint]]) -> EquipmentMatch {
                silhouette(lines).withUnsafeBufferPointer {
                    EquipmentMatch.detect(expected: guide, luma: $0, width: width, height: height, stride: rowBytes)
                }
            }
            let complete = detect(segments)
            var hold = EquipmentHold()
            func sample(_ result: EquipmentMatch, _ time: Double, _ resumed: Bool = false) -> Bool {
                hold.check(result, for: guide, width: width, height: height, now: time, resumed: resumed)
            }
            XCTAssertEqual(complete.station, guide)
            XCTAssertFalse(sample(complete, 1))
            XCTAssertFalse(sample(complete, 1.3))
            XCTAssertTrue(sample(complete, 1.6))
            XCTAssertFalse(hold.reused)
            XCTAssertTrue(sample(complete, 45, true))
            XCTAssertTrue(hold.reused)
            var time = 45.0
            for edge in guide.requiredEdges {
                var blocked = segments
                blocked.remove(at: edge.index)
                let partial = detect(blocked)
                XCTAssertEqual(partial.missingEdge, edge.name, guide.rawValue)
                XCTAssertNotEqual(partial.station, guide, edge.name)
                if guide == .rack { XCTAssertTrue(partial.expected.accepted, "Total coverage alone would pass") }
                time += 20
                XCTAssertFalse(sample(partial, time, true))
                XCTAssertFalse(hold.reused)
                XCTAssertFalse(sample(complete, time + 0.3))
                XCTAssertFalse(sample(complete, time + 0.6))
                XCTAssertTrue(sample(complete, time + 0.9))
            }
            XCTAssertFalse(hold.check(complete, for: guide, width: width + 1, height: height,
                                      now: time + 2, resumed: true))
        }
    }

    func testRepeatSetReusesOnlyAfterFreshMatchingPreview() {
        var hold = EquipmentHold()
        let rack = recognize(silhouette(GymStation.rack.outline))
        func frame(_ match: EquipmentMatch, _ time: Double, _ resumed: Bool = false) -> Bool {
            hold.check(match, for: .rack, width: width, height: height, now: time, resumed: resumed)
        }
        XCTAssertFalse(frame(rack, 1))
        XCTAssertFalse(frame(rack, 1.3))
        XCTAssertTrue(frame(rack, 1.6))
        XCTAssertTrue(frame(rack, 46, true))
        XCTAssertFalse(frame(recognize(silhouette(GymStation.bench.outline)), 70, true))
        XCTAssertFalse(frame(rack, 71))
        XCTAssertFalse(frame(rack, 71.3))
        XCTAssertTrue(frame(rack, 71.6))
        XCTAssertFalse(frame(rack, 380, true))
        XCTAssertFalse(frame(recognize(silhouette(GymStation.rack.outline, xOffset: 22)), 380.4))
    }

    func testAlignedRackPassesButBlankWrongOrDisplacedEquipmentDoesNot() {
        let rack = GymStation.rack.outline
        let aligned = silhouette(rack)
        XCTAssertTrue(fit(aligned, .rack).accepted)
        XCTAssertFalse(fit(aligned, .bench).accepted)
        XCTAssertFalse(fit(silhouette(rack, xOffset: 22), .rack).accepted)
        XCTAssertFalse(fit(silhouette([]), .rack).accepted)
    }

    func testCorrectionOnlyForStrongDisplacedEvidenceAndNeverUnlocks() {
        let lines = GymStation.rack.outline
        func hint(_ bytes: [UInt8]) -> String? {
            bytes.withUnsafeBufferPointer { data in
                fit(bytes, .rack).adjustment(lines: lines, luma: data, width: width, height: height, stride: rowBytes)
            }
        }
        XCTAssertNil(hint(silhouette([])))
        XCTAssertNil(hint(silhouette(lines)))
        for offset in [-22, 22] {
            let displaced = silhouette(lines, xOffset: offset)
            XCTAssertFalse(fit(displaced, .rack).accepted)
            XCTAssertEqual(hint(displaced), offset < 0 ? "镜头向左转一点" : "镜头向右转一点")
        }
    }

    func testAngledLegPressNeedsTheRailAndCorrectPosition() {
        let station = GymStation.legPress
        let outline = station.outline
        let aligned = fit(silhouette(outline), station)
        XCTAssertTrue(aligned.accepted)
        XCTAssertEqual(aligned.matched, 3)
        XCTAssertFalse(fit(silhouette([outline[0], outline[2]]), station).accepted)
        XCTAssertFalse(fit(silhouette(outline, xOffset: 22), station).accepted)
        XCTAssertFalse(fit(silhouette(GymStation.bench.outline), station).accepted)
    }
}
