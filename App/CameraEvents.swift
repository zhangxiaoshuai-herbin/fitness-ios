import Foundation

/// Monotonic time since AVFoundation signalled that this file actually began.
struct CaptureClock: Equatable {
    static let limit = 180
    let startedAt: TimeInterval

    func elapsed(at now: TimeInterval) -> Int {
        let seconds = now - startedAt
        guard seconds.isFinite else { return 0 }
        return Int(min(Double(Self.limit), max(0, seconds)))
    }

    static func label(_ seconds: Int) -> String {
        String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}

// Only the capture queue mutates this ticket. A stop may arrive before the
// movie delegate reports its first frame, including when leaving the screen.
struct CameraRecordingGate {
    private(set) var file: URL?
    private var started = false
    private var stopRequested = false

    mutating func begin(_ url: URL) -> Bool {
        guard file == nil, url.isFileURL else { return false }
        file = url
        started = false
        stopRequested = false
        return true
    }

    mutating func requestStop(_ url: URL) -> Bool {
        guard matches(url), !stopRequested else { return false }
        stopRequested = true
        return started
    }

    mutating func didStart(_ url: URL) -> Bool {
        guard matches(url), !started else { return false }
        started = true
        return stopRequested
    }

    mutating func takeFinished(_ url: URL) -> URL? {
        guard matches(url) else { return nil }
        defer { file = nil }
        return file
    }

    private func matches(_ url: URL) -> Bool {
        guard url.isFileURL, let file else { return false }
        return file == url || file.standardizedFileURL == url.standardizedFileURL
    }
}

// Desired camera state can change while an earlier movie is still being saved.
// The movie's file ticket stays valid independently of preview and framing.
struct CameraLifecycle {
    enum Intent { case closed, running, interrupted, needsRestart }
    private(set) var intent: Intent = .closed
    private(set) var generation = UUID()

    @discardableResult
    mutating func open() -> UUID {
        intent = .running
        generation = UUID()
        return generation
    }

    mutating func close() {
        intent = .closed
        generation = UUID()
    }

    mutating func interrupt(needsRestart: Bool) {
        guard intent != .closed else { return }
        if needsRestart || intent != .needsRestart {
            intent = needsRestart ? .needsRestart : .interrupted
        }
        generation = UUID()
    }

    func accepts(_ request: UUID) -> Bool {
        intent == .running && request == generation
    }
}

// A result belongs to one selection, even when the same station is selected
// again. Delayed measurements must not gain a fresh timestamp at UI delivery.
struct CameraSampleWindow {
    private(set) var generation = UUID()
    private(set) var sampledAt: Double?

    @discardableResult
    mutating func reset() -> UUID {
        generation = UUID()
        sampledAt = nil
        return generation
    }

    mutating func accept(_ request: UUID, sampledAt time: Double, now: Double) -> Bool {
        guard request == generation, time.isFinite, time <= now, now - time < 1,
              sampledAt.map({ time > $0 }) ?? true else { return false }
        sampledAt = time
        return true
    }

    func fresh(at now: Double) -> Bool {
        guard let sampledAt else { return false }
        return now >= sampledAt && now - sampledAt < 1
    }
}

/// One explicit tap authorizes at most one take in this exact live preview.
/// Boxes use normalized camera coordinates and exist only in the capture view.
struct TripodShutter {
    struct Scope: Equatable {
        let workout: UUID
        let photo: UUID
        let framing: UUID
        let movement: String
    }

    enum Observation { case empty, ambiguous, wearer(CGRect) }
    enum Decision: Equatable { case wait, cancel, start }

    let id = UUID()
    let scope: Scope
    let anchor: CGRect
    let tapped: TimeInterval
    private var last: (box: CGRect, time: TimeInterval)?
    private var count = 0
    private var consumed = false

    init(scope: Scope, anchor: CGRect, tapped: TimeInterval) {
        self.scope = scope
        self.anchor = anchor
        self.tapped = tapped
    }

    func active(_ current: Scope?, now: TimeInterval) -> Bool {
        !consumed && current == scope && now >= tapped && now - tapped < 8.5
    }

    private func close(_ a: CGRect, _ b: CGRect) -> Bool {
        let bounds = CGRect(x: 0, y: 0, width: 1, height: 1)
        guard !a.isEmpty, !b.isEmpty, bounds.contains(a), bounds.contains(b) else { return false }
        return abs(a.midX - b.midX) <= min(0.055, min(a.width, b.width) * 0.42)
            && abs(a.midY - b.midY) <= min(0.09, min(a.height, b.height) * 0.42)
            && min(a.width, b.width) >= max(a.width, b.width) * 0.60
            && min(a.height, b.height) >= max(a.height, b.height) * 0.72
    }

    mutating func observe(_ result: Observation, current: Scope?,
                          requested: TimeInterval, now: TimeInterval) -> Decision {
        guard active(current, now: now), requested >= tapped, requested <= now else {
            consumed = true
            return .cancel
        }
        if case .ambiguous = result {
            consumed = true
            return .cancel
        }
        // A walk back to the machine may leave the camera empty. Do not let
        // an in-flight image from the countdown count toward a start.
        guard requested - tapped >= 5, now - requested < 0.55,
              case let .wearer(box) = result, close(anchor, box) else {
            last = nil
            count = 0
            return .wait
        }
        if let last, requested - last.time >= 0.08, requested - last.time < 0.75,
           close(last.box, box) {
            count += 1
        } else {
            count = 1
        }
        last = (box, requested)
        guard count == 3 else { return .wait }
        consumed = true
        return .start
    }
}
