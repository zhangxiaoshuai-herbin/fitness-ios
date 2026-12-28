import Foundation

/// Sparse edge directions from the two outer strips, kept only in the camera view.
/// Nothing from the centre (where the lifter stands) or the camera buffer is retained.
struct TripodEdges: Sendable {
    private let width: Int
    private let height: Int
    private let patches: [[Int]]

    init?(luma: UnsafeBufferPointer<UInt8>, width: Int, height: Int, stride: Int) {
        guard width >= 160, height > width, stride >= width, height <= luma.count / stride else { return nil }
        self.width = width
        self.height = height
        let d = max(1, width / 240)
        var strips = [[Int]]()
        // Eight small patches on each side. Movement through one corner is
        // common in a narrow portrait crop, even on a perfectly still tripod.
        for index in 0..<16 {
            var patch = [Int]()
            var horizontal = 0, vertical = 0
            patch.reserveCapacity(440)
            for row in 0..<20 {
                let y = height * (200 + 1200 * (index / 2) + 55 * row) / 10000
                for column in 1...11 {
                    let x = max(d, width * column / 165)
                    let i = y * stride + (index % 2 == 0 ? x : width - x - 1)
                    let dx = Int(luma[i + d]) - Int(luma[i - d])
                    let dy = Int(luma[i + d * stride]) - Int(luma[i - d * stride])
                    // Clip very strong edges and ignore sensor noise.
                    let gx = abs(dx) < 10 ? 0 : min(64, max(-64, dx))
                    let gy = abs(dy) < 10 ? 0 : min(64, max(-64, dy))
                    if gx != 0 { horizontal += 1 }
                    if gy != 0 { vertical += 1 }
                    patch.append(gx)
                    patch.append(gy)
                }
            }
            strips.append(horizontal >= 2 && vertical >= 2 ? patch : [])
        }
        let useful = strips.indices.filter { !strips[$0].isEmpty }
        guard useful.count >= 4, Set(useful.map(Self.quadrant)).count >= 3 else { return nil }
        patches = strips
    }

    private static func quadrant(_ index: Int) -> Int {
        (index / 8) * 2 + index % 2
    }

    func matches(_ next: Self) -> Bool {
        guard width == next.width, height == next.height else { return false }
        var lost = [0, 0, 0, 0], agreed = lost
        for i in patches.indices {
            let q = Self.quadrant(i)
            let a = patches[i], b = next.patches[i]
            guard !a.isEmpty else { continue }
            if b.isEmpty {
                // Count the original patches individually. New texture elsewhere
                // must not compensate for the lens being covered on one side.
                lost[q] += 1
                if lost[q] >= 2 { return false }
                continue
            }
            guard a.count == b.count else { return false }
            var dot = 0, aa = 0, bb = 0
            for i in a.indices {
                dot += a[i] * b[i]
                aa += a[i] * a[i]
                bb += b[i] * b[i]
            }
            if Double(dot) >= 0.91 * sqrt(Double(aa) * Double(bb)) { agreed[q] += 1 }
        }
        return agreed.reduce(0, +) >= 4 && agreed.filter { $0 > 0 }.count >= 3
    }
}

/// A full-body check can be reused only after a deliberate return from a saved take.
/// An untextured scene can still be checked by hand, but never grants a repeat.
struct FullBodyFraming {
    struct Reference {
        let edges: TripodEdges
        let started: Double
    }

    private(set) var confirmed = false
    private(set) var reused = false
    private var pending: Reference?
    private var anchor: TripodEdges?
    private var latest: TripodEdges?
    private var sampledAt: Double?
    private var matches = 0

    init(repeating reference: Reference? = nil) {
        pending = reference
    }

    mutating func confirm(_ value: Bool, now: Double) {
        pending = nil
        reused = false
        confirmed = value
        anchor = value && fresh(now) ? latest : nil
    }

    mutating func sample(_ edges: TripodEdges?, at time: Double) {
        guard time.isFinite, sampledAt.map({ time > $0 }) ?? true else { return }
        if let previous = sampledAt, time - previous >= 1 {
            self = Self()
        }
        sampledAt = time
        latest = edges
        if let pending {
            guard time >= pending.started, time - pending.started <= 300,
                  let edges, pending.edges.matches(edges) else {
                self.pending = nil
                return
            }
            matches += 1
            if matches >= 2 {
                anchor = pending.edges
                confirmed = true
                reused = true
                self.pending = nil
            }
        } else if let anchor, edges.map({ anchor.matches($0) }) != true {
            confirm(false, now: time)
        }
    }

    func fresh(_ now: Double) -> Bool {
        guard let sampledAt else { return false }
        return now >= sampledAt && now - sampledAt < 1
    }

    func reference(now: Double) -> Reference? {
        guard confirmed, fresh(now), let anchor else { return nil }
        return Reference(edges: anchor, started: now)
    }
}
