import Foundation
import CoreGraphics

extension GymStation {
    var voiceStart: String? {
        switch self {
        case .airSquat: "脚踩稳，起身时胸口和臀部一起向上。"
        case .rack: "脚踩稳，肩上的杠和臀部一起升起。"
        case .pushup: "收紧腹部，胸口和髋一起下、一起起。"
        default: nil
        }
    }
}

enum LiveCoachEvent: Equatable {
    case matched
    case returned(SideViewCue.Issue?)
    case lost
}

/// No camera images leave the sampler. Only this recording's previous
/// observation, transient pose profiles and current repetition are retained.
struct LiveRepCoach {
    let reference: TrainingAppearance
    let station: GymStation
    private var prior: PoseFrame?
    private var continuity: TrainingAppearance.ClipContinuity?
    // A missing detection can reset the two-vote start without giving the
    // next lane permission to inherit a candidate. Never store this in the
    // training photo. Its camera angle may differ from this recording.
    private var startingTorso: TorsoLocation?
    private var verified = false
    private(set) var stopped = false
    private var segment: LiveCoachSegment

    init(reference: TrainingAppearance, station: GymStation) {
        self.reference = reference
        self.station = station
        segment = LiveCoachSegment(pushup: station == .pushup)
    }

    // At 24 fps a 95 ms minimum takes every third frame. Request every
    // second frame only during an observed rise. Never synthesize a frame.
    func shouldSample(at time: Double, after previous: Double) -> Bool {
        let fast = verified && segment.rising
        return !stopped && time.isFinite && time - previous >= (fast ? 0.061 : 0.095)
    }

    mutating func lose() -> LiveCoachEvent? {
        guard !stopped else { return nil }
        stopped = true
        startingTorso = nil
        prior = nil
        continuity = nil
        segment = LiveCoachSegment(pushup: station == .pushup)
        return .lost
    }

    mutating func consume(_ frame: PoseFrame) -> LiveCoachEvent? {
        guard !stopped, station.voiceStart != nil else { return nil }
        guard frame.time.isFinite, frame.people.count == 1, frame.association.isDistinct(0) else {
            return verified ? lose() : resetCandidate()
        }
        let person = frame.people[0]
        if let startingTorso, startingTorso.changesLane(to: person.torso, width: frame.image.width,
                                                       height: frame.image.height) {
            return lose()
        }
        if let previous = prior {
            let elapsed = frame.time - previous.time
            guard elapsed > 0, elapsed <= 0.26,
                  previous.image.width == frame.image.width, previous.image.height == frame.image.height,
                  previous.people[0].torso.uniqueMatch(in: [person.torso]) == 0,
                  continuity?.conflicts(from: previous, selected: 0, to: frame, candidate: 0) == false
            else { return verified ? lose() : resetCandidate() }
        }
        let pushup = station == .pushup
        let l = ClipPoseReader.limb(person, side: .left, image: frame.image, usesKnee: !pushup, usesPushup: pushup)
        let r = ClipPoseReader.limb(person, side: .right, image: frame.image, usesKnee: !pushup, usesPushup: pushup)
        let extended = (l?.angle ?? 0) >= 150 && (r?.angle ?? 0) >= 150
        if !verified {
            // Two independent outfit matches in a stable starting position.
            guard extended, reference.match(in: frame) == 0 else { return resetCandidate() }
            if prior == nil {
                if startingTorso == nil { startingTorso = person.torso }
                continuity = TrainingAppearance.ClipContinuity(person: person, image: frame.image)
                prior = frame
                return nil
            }
            verified = true
            startingTorso = nil
            prior = frame
            _ = segment.add(person, width: frame.image.width, height: frame.image.height, time: frame.time,
                            left: l, right: r)
            return .matched
        }
        prior = frame
        guard let event = segment.add(person, width: frame.image.width, height: frame.image.height,
                                      time: frame.time, left: l, right: r) else { return nil }
        // A final full outfit check is mandatory before any feedback.
        guard extended, reference.match(in: frame) == 0 else { return lose() }
        return event
    }

    private mutating func resetCandidate() -> LiveCoachEvent? {
        prior = nil
        continuity = nil
        return nil
    }
}

struct LiveCoachSegment {
    let pushup: Bool
    private var motion = BilateralMovementTrack()
    var rising: Bool { !pushup && motion.risingTogether }
    private var side: SideViewTrack
    private var start: Double?
    private var last: Double?
    private var count = 0

    init(pushup: Bool) {
        self.pushup = pushup
        side = SideViewTrack(pushup: pushup)
    }

    mutating func add(_ person: PosePerson, width: Int, height: Int, time: Double,
                      left: LimbSample?, right: LimbSample?) -> LiveCoachEvent? {
        guard time.isFinite else { self = Self(pushup: pushup); return nil }
        let extended = (left?.angle ?? 0) >= 150 && (right?.angle ?? 0) >= 150
        if let last, time <= last || time - last > 0.26 || time - (start ?? time) > 15 {
            self = Self(pushup: pushup)
        }
        guard start != nil || extended else { return nil }
        if start == nil { start = time }
        last = time
        count += 1
        side.add(person, width: width, height: height, at: time)
        motion.add(left: left, right: right, at: time)
        guard extended, let begin = start else { return nil }
        let result = motion.review(start: begin, end: time, samples: count, stop: nil,
                                   processingSeconds: 0, usesKnee: !pushup)
        let completedSide = side
        // Reset at each stable extension, including after a disputed cycle.
        self = Self(pushup: pushup)
        start = time
        last = time
        count = 1
        side.add(person, width: width, height: height, at: time)
        motion.add(left: left, right: right, at: time)
        guard result.completions.count == 1, !result.interrupted, !result.needsCoverageReview,
              result.hasUsableCoverage, result.completions[0] >= time - 0.26 else { return nil }
        return .returned(completedSide.firstCue(in: result)?.issue)
    }
}

/// A new instance belongs to exactly one movie. No queue of late spoken cues.
struct LiveVoicePolicy {
    enum Mode: String, CaseIterable { case full = "全程提示", rest = "只在组间" }
    let station: GymStation
    let mode: Mode
    let previous: SideViewCue.Issue?
    private(set) var matched = false
    private(set) var ended = false
    private var lastSpoken: Double?
    private var lastIssue: SideViewCue.Issue?
    private var pending: SideViewCue.Issue?

    init(station: GymStation, mode: Mode, previous: SideViewCue.Issue? = nil) {
        self.station = station
        self.mode = mode
        self.previous = previous
    }

    private func words(_ issue: SideViewCue.Issue, previous: Bool) -> String? {
        let when = previous ? "上组" : "刚才"
        switch (station, issue) {
        case (.airSquat, .hipsFirst): return when + "臀部先起来了，胸口一起起。"
        case (.rack, .hipsFirst): return when + "臀部先起来了，让杠和臀一起起。"
        case (.pushup, .hipsHigh): return when + "臀部偏高，肩髋踝排成一线。"
        case (.pushup, .hipsLow): return when + "髋部下沉了，收紧腹部，胸髋一起起。"
        default: return nil
        }
    }

    mutating func handle(_ event: LiveCoachEvent, sampled: Double, now: Double) -> String? {
        guard !ended else { return nil }
        guard event != .lost, now >= sampled, now - sampled <= 0.45 else {
            ended = true
            pending = nil
            return nil
        }
        switch event {
        case .matched:
            guard !matched else { return nil }
            matched = true
            guard mode == .full else { return nil }
            lastSpoken = now
            return previous.flatMap { words($0, previous: true) } ?? station.voiceStart
        case .returned(let issue):
            guard matched else { return nil }
            // A later verified return supersedes any unsaid correction,
            // including one queued during the opening cue's cooldown.
            pending = nil
            guard let issue else { lastIssue = nil; return nil }
            guard let cue = words(issue, previous: false), lastIssue != issue else { return nil }
            pending = issue
            guard mode == .full, now - (lastSpoken ?? -.infinity) >= 4 else { return nil }
            lastIssue = issue
            lastSpoken = now
            pending = nil
            return cue
        case .lost: return nil
        }
    }

    mutating func finish() -> String? {
        guard !ended, matched else { ended = true; return nil }
        ended = true
        return pending.flatMap { words($0, previous: false) }
    }
}
