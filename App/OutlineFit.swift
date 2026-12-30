import Foundation

struct OutlineFit {
    // Edge offsets, not images. Require a fresh, unique fit even on a repeat set.
    var offsets: [Int] = []
    let matched: Int
    let total: Int
    let coverage: Double
    var accepted: Bool { matched >= max(3, (total*2 + 2)/3) && coverage >= 0.64 }

    // A better fit at an offset is a hint, never a capture approval. Only
    // the original unshifted guide can satisfy the alignment gate.
    func adjustment(lines: [[CGPoint]], luma: UnsafeBufferPointer<UInt8>,
                    width: Int, height: Int, stride: Int, discovering guide: GymStation? = nil) -> String? {
        guard !accepted, !lines.isEmpty, width >= 48, height >= 48 else { return nil }
        let shifts: [(Double, Double, Double, String)] = [
            (-1, 0, 0, "镜头向左转一点"), (1, 0, 0, "镜头向右转一点"),
            (0, -1, 0, "升高三脚架，保持手机竖直"), (0, 1, 0, "降低三脚架，保持手机竖直"),
            (0, 0, -2, "把三脚架往前移一点"), (0, 0, 2, "把三脚架往后移一点")
        ]
        let required = guide?.requiredEdges.map { $0.index } ?? []
        var best = coverage, runnerUp = coverage
        var hint: String?
        for (x, y, zoom, text) in shifts {
            var score = 0.0
            for amount in [0.04, 0.08, 0.12] {
                let moved: [[CGPoint]] = lines.map { line in
                    line.map { point -> CGPoint in
                        let px = Double(point.x), py = Double(point.y)
                        let dx = amount * (x + zoom * (px - 0.5))
                        let dy = amount * (y + zoom * (py - 0.5))
                        return CGPoint(x: px + dx, y: py + dy)
                    }
                }
                let fit = Self.measure(lines: moved, luma: luma, width: width, height: height,
                                       stride: stride, required: required)
                if fit.accepted && (guide == nil || fit.coverage >= 0.80) { score = max(score, fit.coverage) }
            }
            if score > best {
                runnerUp = best
                best = score
                hint = text
            } else { runnerUp = max(runnerUp, score) }
        }
        return best >= coverage + 0.18 && best >= runnerUp + 0.08 ? hint : nil
    }

    // Test for a continuous edge parallel to each guide, with a small allowance
    // for its thickness. Isolated high-contrast pixels do not qualify a line.
    static func measure(lines: [[CGPoint]], luma: UnsafeBufferPointer<UInt8>,
                        width: Int, height: Int, stride: Int, required: [Int] = []) -> OutlineFit {
        guard width >= 48, height >= 48, stride >= width, luma.count >= height * stride else {
            return OutlineFit(matched: 0, total: 0, coverage: 0)
        }
        let w = Double(width-1), h = Double(height-1)
        let thickness = max(1.5, Double(min(width,height)) * 0.005)
        let tolerance = max(2, Double(min(width,height)) * 0.018)
        func sample(_ x: Double, _ y: Double) -> Double {
            let px = min(width-1, max(0, Int(x.rounded())))
            let py = min(height-1, max(0, Int(y.rounded())))
            return Double(luma[py*stride + px])
        }
        var offsets: [Int] = []
        var scores: [Double] = []
        for line in lines {
            for (a,b) in zip(line, line.dropFirst()) {
                let dx = (b.x-a.x)*w, dy = (b.y-a.y)*h
                let length = hypot(dx,dy)
                guard length >= thickness*5 else {
                    if required.contains(offsets.count) { return OutlineFit(matched: 0, total: 0, coverage: 0) }
                    offsets.append(99) // Keep subsequent guide segment indices stable.
                    continue
                }
                let tx = dx/length, ty = dy/length, nx = -ty, ny = tx
                var best = 0, bestOffset = 0
                for offset in -5...5 {
                    var hits = 0
                    let shift = Double(offset)*tolerance/5
                    for i in 1...20 {
                        let t = Double(i)/21
                        let x = a.x*w + dx*t + nx*shift, y = a.y*h + dy*t + ny*shift
                        let normal = abs(sample(x+nx*thickness,y+ny*thickness)-sample(x-nx*thickness,y-ny*thickness))
                        let along = abs(sample(x+tx*thickness,y+ty*thickness)-sample(x-tx*thickness,y-ty*thickness))
                        if normal >= 17 && normal >= along*1.25 { hits += 1 }
                    }
                    if hits > best || (hits == best && abs(offset) < abs(bestOffset)) {
                        best = hits
                        bestOffset = offset
                    }
                }
                // Only speculative guides may exit early. A selected guide
                // needs the complete measurement to explain missing edges.
                if best < 11 && required.contains(offsets.count) {
                    return OutlineFit(matched: 0, total: 0, coverage: 0)
                }
                offsets.append(best >= 11 ? bestOffset : 99)
                scores.append(Double(best)/20)
            }
        }
        return OutlineFit(offsets: offsets, matched: scores.filter { $0 >= 0.55 }.count, total: scores.count,
                          coverage: scores.isEmpty ? 0 : scores.reduce(0,+)/Double(scores.count))
    }
}

// This overlay can never authorize capture or seed the next set.
struct EquipmentHint: Equatable {
    let station: GymStation
    let text: String
    var mirrored = false
}

struct EquipmentMatch {
    let station: GymStation?
    let expected: OutlineFit
    let ambiguous: Bool
    let missingEdge: String?
    var hint: EquipmentHint? = nil
    var mirrored = false

    static func missingEdge(for guide: GymStation, in fit: OutlineFit, mirrored: Bool = false) -> String? {
        guard let missing = guide.requiredEdges.first(where: { edge in
            !fit.offsets.indices.contains(edge.index) || fit.offsets[edge.index] == 99
        }) else { return nil }
        if mirrored && guide == .bench {
            if missing.index == 4 { return "右侧支脚" }
            if missing.index == 5 { return "左侧支脚" }
        }
        return missing.name
    }

    static func detect(expected: GymStation?, luma: UnsafeBufferPointer<UInt8>,
                       width: Int, height: Int, stride: Int) -> Self {
        var target = OutlineFit(matched: 0, total: 0, coverage: 0)
        var targetMirrored = false
        var candidates: [(GymStation, Bool, OutlineFit)] = []
        var unaligned: [(GymStation, Bool, OutlineFit)] = []
        for guide in GymStation.allCases where guide != .airSquat {
            for mirrored in guide.viewDirections {
                let lines = guide.lines(mirrored: mirrored)
                let fit = OutlineFit.measure(lines: lines, luma: luma, width: width, height: height, stride: stride)
                if guide == expected && (!mirrored || fit.coverage > target.coverage) {
                    target = fit
                    targetMirrored = mirrored
                }
                if fit.accepted && missingEdge(for: guide, in: fit) == nil {
                    candidates.append((guide, mirrored, fit))
                } else if (expected == nil || guide == expected) && !fit.accepted {
                    unaligned.append((guide, mirrored, fit))
                }
            }
        }
        // A frame matching both sides is ambiguous, even on a preset.
        if candidates.count == 1, let (guide, mirrored, fit) = candidates.first,
           expected == nil || guide == expected {
            target = fit
            targetMirrored = mirrored
        }
        var hint: EquipmentHint?
        if candidates.isEmpty {
            for (guide, mirrored, fit) in unaligned {
                if let text = fit.adjustment(lines: guide.lines(mirrored: mirrored), luma: luma,
                                             width: width, height: height, stride: stride, discovering: guide) {
                    if hint != nil { hint = nil; break }
                    hint = EquipmentHint(station: guide, text: text, mirrored: mirrored)
                }
            }
        }
        if expected != nil, let hint, let view = unaligned.first(where: { $0.1 == hint.mirrored }) {
            target = view.2
            targetMirrored = hint.mirrored
        }
        return Self(station: candidates.count == 1 ? candidates.first?.0 : nil,
                    expected: target, ambiguous: candidates.count > 1,
                    missingEdge: expected.flatMap { missingEdge(for: $0, in: target, mirrored: targetMirrored) },
                    hint: hint, mirrored: targetMirrored)
    }
}

// Require two fresh, consistent frames before giving a direction. Drop an
// obsolete direction immediately, including when the machine comes into place.
struct EquipmentHintHold {
    private var prior: EquipmentHint?
    private var width = 0, height = 0
    private var sampled = -1.0

    mutating func update(_ frame: EquipmentFrame?, at time: Double, now: Double,
                         confirmedBody: Bool) -> EquipmentHint? {
        guard !confirmedBody, time.isFinite, now >= time, now - time < 0.45,
              let frame, !frame.match.ambiguous else {
            self = Self()
            return nil
        }
        let continuous = width == frame.width && height == frame.height &&
            time > sampled && time - sampled <= 0.65
        let current: EquipmentHint
        let stable: Bool
        if let station = frame.match.station {
            // Keep the same orange outline while exact matches accumulate.
            current = EquipmentHint(station: station, text: "保持手机不动", mirrored: frame.match.mirrored)
            stable = continuous && prior?.station == station && prior?.mirrored == current.mirrored
        } else if let suggestion = frame.match.hint {
            current = suggestion
            stable = continuous && prior == current
        } else {
            self = Self()
            return nil
        }
        prior = current
        width = frame.width
        height = frame.height
        sampled = time
        return stable ? current : nil
    }
}

// Only automatic capture may release its current guide. Seeing a different
// machine can restart discovery, never authorize a recording.
struct EquipmentRescan {
    private var last = -1.0
    private var from: GymStation?
    private var candidate: GymStation?
    private var candidateMirrored = false
    private var width = 0, height = 0, count = 0

    mutating func needsSearch(_ frame: EquipmentFrame, for guide: GymStation, automatic: Bool,
                              at time: Double, now: Double) -> Bool {
        let match = frame.match
        guard automatic, time.isFinite, now >= time, now - time < 0.45,
              !match.ambiguous, match.station != guide,
              frame.width > 0, frame.height > 0 else {
            self = Self()
            return false
        }
        // Keep a useful alignment instruction while the expected machine
        // is still visible. Covering a rail shouldn't immediately hide it.
        if match.station == nil && (frame.adjustment != nil || match.expected.coverage >= 0.55) {
            self = Self()
            return false
        }
        let continuous = from == guide && candidate == match.station && candidateMirrored == match.mirrored &&
            width == frame.width && height == frame.height && time > last && time - last <= 0.65
        count = continuous ? count + 1 : 1
        from = guide
        candidate = match.station
        candidateMirrored = match.mirrored
        last = time
        width = frame.width
        height = frame.height
        return count >= (candidate == nil ? 4 : 2)
    }
}

// One per camera view. A repeat set may skip the initial hold, never the live
// measurement. Reusing a fixed baseline also prevents accumulated slow drift.
struct EquipmentHold {
    private var station: GymStation?
    private var width = 0, height = 0, frames = 0
    private var offsets: [Int] = []
    private var last = -1.0
    private(set) var reused = false
    private(set) var mirrored = false

    // Discover a guide only. A bench says nothing about the exercise or person.
    mutating func discover(_ frame: EquipmentFrame?, at time: Double, confirmedBody: Bool) -> GymStation? {
        guard !confirmedBody, let frame, let candidate = frame.match.station else {
            self = Self()
            return nil
        }
        return check(frame.match, for: candidate, width: frame.width, height: frame.height, now: time)
            ? candidate : nil
    }

    mutating func check(_ match: EquipmentMatch, for guide: GymStation, width w: Int,
                        height h: Int, now: Double, resumed: Bool = false) -> Bool {
        guard now.isFinite, match.station == guide, !match.ambiguous, match.missingEdge == nil, match.expected.accepted else {
            self = Self()
            return false
        }
        let current = match.expected.offsets
        let continuous = station == guide && mirrored == match.mirrored && width == w && height == h && now > last &&
            now - last <= (resumed && frames == 3 ? 300 : 0.65) &&
            offsets.count == current.count && !current.isEmpty &&
            zip(offsets, current).allSatisfy { abs($0.0 - $0.1) <= 2 }
        if !continuous || (resumed && frames < 3) {
            reused = false
            station = guide
            mirrored = match.mirrored
            width = w
            height = h
            offsets = current
            frames = 0
        }
        if resumed && continuous && frames == 3 { reused = true }
        frames = min(frames + 1, 3)
        last = now
        return frames == 3
    }
}

// The analysis queue sends only measurements. The camera owner applies them
// after checking the preview generation, acquisition time and selected guide.
struct EquipmentFrame {
    let match: EquipmentMatch
    let width: Int
    let height: Int
    let adjustment: String?
}

struct EquipmentFrameTime {
    let after: Double
    private var previous: Double?

    init(after: Double) { self.after = after }

    mutating func captureTime(frame: Double, clock: Double, uptime: Double) -> Double? {
        let age = clock - frame
        guard after.isFinite, frame.isFinite, uptime.isFinite, frame > after,
              age >= 0, age < 0.45, previous.map({ frame > $0 }) ?? true else { return nil }
        previous = frame
        return uptime - age
    }
}
