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
