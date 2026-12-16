import Foundation

/// Timing is local to one run. Time spent in the queue or background is never
/// included. Wait for three advances before estimating from observed throughput.
struct AnalysisPace {
    private(set) var fraction = 0.0
    private var secondsPerUnit: Double?
    private var advances = 0
    private var lastSample: Double?

    mutating func resetEstimate() {
        secondsPerUnit = nil
        advances = 0
        lastSample = nil
    }

    mutating func record(_ value: Double, at time: Double) {
        guard value.isFinite, time.isFinite, value > fraction, fraction < 1 else { return }
        let next = min(1, value)
        if let lastSample {
            let elapsed = time - lastSample
            guard elapsed > 0 else { return }
            let duration = elapsed / (next - fraction)
            if elapsed > 30 || !duration.isFinite {
                secondsPerUnit = nil
                advances = 0
            } else {
                secondsPerUnit = secondsPerUnit.map { $0 * 0.7 + duration * 0.3 } ?? duration
                advances += 1
            }
        }
        fraction = next
        lastSample = time
    }

    func remaining(at time: Double) -> Int? {
        guard fraction >= 0.1, fraction < 1, advances >= 3,
              let secondsPerUnit, let lastSample, time >= lastSample, time - lastSample < 10 else { return nil }
        let remaining = secondsPerUnit * (1 - fraction)
        guard remaining.isFinite, remaining > 0, remaining <= 86400 else { return nil }
        // Quantize to avoid a fluctuating second-by-second promise.
        let step: Double = remaining < 10 ? 1 : (remaining < 90 ? 5 : 30)
        return max(1, Int((remaining / step).rounded()) * Int(step))
    }

    func estimate(at time: Double) -> String? {
        guard let seconds = remaining(at: time) else { return nil }
        if seconds < 90 { return "本段约剩 \(seconds) 秒" }
        return "本段约剩 \(Int((Double(seconds) / 60).rounded())) 分钟"
    }

    var percent: String {
        min(0.99, fraction).formatted(.percent.precision(.fractionLength(0)))
    }
}

struct WorkoutVideoReport {
    enum Phase: Equatable {
        case running, queued, paused, failed, choose, check, complete, playback

        var needsAction: Bool {
            switch self {
            case .check, .failed, .choose: true
            default: false
            }
        }
    }

    /// A completed analysis or a verified count never writes a training set.
    /// Rebuild this state from the current workout each time the report opens.
    enum Accounting: Equatable {
        case unavailable, invalidLink, unconfirmed, zero
        case notRecorded(confirmed: Int)
        case recorded(reps: Int)
        case mismatch(confirmed: Int, recorded: Int)

        var needsAction: Bool {
            switch self {
            case .notRecorded, .mismatch: true
            default: false
            }
        }

        init(clip: TrainingClip, sets: [SetRecord]?) {
            guard let sets, clip.workoutID != nil, clip.recordedExerciseName != nil else { self = .unavailable; return }
            // A later edit or clearing the verification leaves the actual set intact.
            if sets.contains(where: { $0.videoClipID == clip.id }) {
                guard let linked = FitnessStore.VideoSetContext(clip: clip, sets: sets)?.linked else {
                    self = .invalidLink
                    return
                }
                if let count = clip.confirmedRepetitions, count != linked.reps {
                    self = .mismatch(confirmed: count, recorded: linked.reps)
                } else {
                    self = .recorded(reps: linked.reps)
                }
                return
            }
            guard let count = clip.confirmedRepetitions else { self = .unconfirmed; return }
            self = count == 0 ? .zero : .notRecorded(confirmed: count)
        }
    }

    struct Replay {
        let tempo: RepTempo?
        let isExcerpt: Bool
        let comparison: RepComparison?
        let showsBends: Bool
    }

    struct Item: Identifiable {
        let clip: TrainingClip
        let number: Int
        let phase: Phase
        let accounting: Accounting
        var id: UUID { clip.id }
        var needsAction: Bool { phase.needsAction || accounting.needsAction }

        // A previous review stays on disk for retry/cancel. Never mix its
        // timestamps with the next subject or range while analysis is pending.
        var currentReview: MotionReview? {
            guard phase == .complete || phase == .check else { return nil }
            return clip.review
        }

        var replayNotice: String? {
            if accounting == .invalidLink { return "无法确认这段录像对应的训练组，请核对训练记录。" }
            guard let motion = currentReview, !motion.completions.isEmpty else { return nil }
            let automatic = motion.completions.count
            if let verified = clip.confirmedRepetitions, verified != automatic {
                return "自动识别 \(automatic) 次，你核对了 \(verified) 次。回看时间点按自动识别标注。"
            }
            switch accounting {
            case let .recorded(recorded), let .mismatch(_, recorded):
                if recorded != automatic {
                    return "自动识别 \(automatic) 次，训练里已记 \(recorded) 次。回看时间点按自动识别标注。"
                }
            default: break
            }
            return nil
        }

        var replay: Replay? {
            guard let motion = currentReview, replayNotice == nil,
                  !clip.isLegPress || clip.confirmedRepetitions != nil else { return nil }
            let excerpt = motion.startsMidClip || motion.requestedEnd != nil
            let tempo = motion.comparableTempo(confirmed: clip.confirmedRepetitions)
            let full = phase == .complete && !motion.needsCountCheck
            let comparison = full ? RepComparison(review: motion, confirmed: clip.confirmedRepetitions) : nil
            let hasBothFrames = comparison?.first.frame != nil && comparison?.second.frame != nil
            let showsBends = full && !hasBothFrames && !motion.bendHighlights.isEmpty
            guard tempo != nil || showsBends else { return nil }
            return Replay(tempo: tempo, isExcerpt: excerpt, comparison: comparison, showsBends: showsBends)
        }

        // An automatic count is an optional shortcut, never a recorded set.
        var suggestedCount: Int? {
            guard accounting == .unconfirmed else { return nil }
            return editorSuggestion
        }

        // The library also lets a user verify a clip before attaching it.
        var editorSuggestion: Int? {
            guard phase == .complete, accounting == .unconfirmed || accounting == .unavailable else { return nil }
            return clip.suggestedCount
        }

        func canSaveVerification(from snapshot: TrainingClip, prefilled: Int?) -> Bool {
            guard clip.id == snapshot.id, clip.workoutID == snapshot.workoutID,
                  clip.confirmedRepetitions == snapshot.confirmedRepetitions else { return false }
            // Manual entry remains possible while a fresh analysis finishes.
            guard let prefilled else { return true }
            return clip == snapshot && editorSuggestion == prefilled
        }

        var showsAnalysisSeparately: Bool {
            switch phase {
            case .running, .queued, .paused, .failed:
                return accounting != .unavailable && accounting != .unconfirmed
            default: return false
            }
        }

        init(clip: TrainingClip, number: Int, phase: Phase, sets: [SetRecord]? = nil) {
            self.clip = clip
            self.number = number
            self.phase = phase
            self.accounting = Accounting(clip: clip, sets: sets)
        }

        var reviewTarget: (label: String, time: Double)? {
            guard phase == .check, let motion = clip.review else { return nil }
            if motion.interrupted || motion.hasTrackingGaps || motion.stopReason != nil ||
                motion.jointGapRange != nil || motion.unconfirmedBendTime != nil {
                return motion.reviewLink
            }
            if motion.startsMidClip { return ("从片头核对次数", 0) }
            if let cutoff = motion.requestedEnd { return ("回看未分析的片尾", max(0, cutoff - 1)) }
            return ("回看整组核对次数", 0)
        }
    }

    let items: [Item]
    let unsaved: Int

    var running: Item? { items.first { $0.phase == .running } }
    var actionable: [Item] { items.filter(\.needsAction) }
    var reviewQueue: [Item] { items.filter { $0.needsAction || $0.suggestedCount != nil } }

    func count(_ phase: Phase) -> Int { items.filter { $0.phase == phase }.count }

    var summary: String {
        var parts: [String] = []
        for (phase, name) in [(Phase.running, "分析中"), (.queued, "排队"), (.paused, "待恢复"),
                              (.failed, "需重试"), (.choose, "待选人"), (.check, "待核对"),
                              (.complete, "已有结果"), (.playback, "仅回看")] {
            let n = count(phase)
            if n > 0 { parts.append("\(n) 段" + name) }
        }
        if unsaved > 0 { parts.append("\(unsaved) 段待保存") }
        return parts.joined(separator: " · ")
    }

    static func phase(for clip: TrainingClip, running: UUID?, queued: Bool, failed: Bool) -> Phase {
        if running == clip.id { return .running }
        if queued { return .queued }
        if failed || clip.analysisFailure != nil { return .failed }
        if clip.pendingAnalysis != nil { return .paused }
        if clip.confirmedRepetitions != nil { return .complete }
        // Leg-press clips from earlier versions carry no camera-angle evidence.
        // A side-view count is useful for replay, but still needs a manual check.
        if clip.isLegPress { return .check }
        if let review = clip.review {
            return review.needsCountCheck ? .check : .complete
        }
        if clip.canAnalyze { return .choose }
        return clip.recordedExerciseName == nil ? .playback : .check
    }
}

extension TrainingClip {
    var isLegPress: Bool { station == GymStation.legPress.rawValue }

    var countingHeadline: String? {
        guard let review else { return nil }
        if isLegPress, confirmedRepetitions == nil, !review.needsCountCheck {
            return "侧拍识别 \(review.completions.count) 次，待核对"
        }
        return review.headline
    }

    var suggestedCount: Int? {
        guard canAnalyze, !isLegPress, confirmedRepetitions == nil, pendingAnalysis == nil, analysisFailure == nil,
              let review, !review.needsCountCheck, (1...999).contains(review.completions.count) else { return nil }
        return review.completions.count
    }
}

extension MotionReview {
    var needsCountCheck: Bool {
        interrupted || hasTrackingGaps || stopReason != nil || !hasUsableCoverage || needsCoverageReview ||
            startsMidClip || requestedEnd != nil || completions.isEmpty
    }
}

extension FitnessStore {
    // Resolve by ID when visiting from the library too. The navigation snapshot
    // may predate a retry, a changed set, attachment to a workout, or deletion.
    func videoReportItem(for clipID: UUID) -> WorkoutVideoReport.Item? {
        guard let index = clips.firstIndex(where: { $0.id == clipID }) else { return nil }
        let clip = clips[index]
        let number = clips[index...].lazy.filter { $0.workoutID == clip.workoutID }.count
        return videoItem(clip, number: number, sets: clip.workoutID.flatMap { videoSets(for: $0) })
    }

    private func videoItem(_ clip: TrainingClip, number: Int, sets: [SetRecord]?) -> WorkoutVideoReport.Item {
        let phase = WorkoutVideoReport.phase(for: clip, running: analyzingClip,
            queued: queuedAnalysisPosition(for: clip.id) != nil, failed: analysisFailures[clip.id] != nil)
        return WorkoutVideoReport.Item(clip: clip, number: number, phase: phase, sets: sets)
    }

    func videoReport(for workoutID: UUID) -> WorkoutVideoReport {
        let recordings = clips.filter { $0.workoutID == workoutID }
        let unsaved = pendingPhoneClips(for: workoutID).count
        guard !recordings.isEmpty else { return WorkoutVideoReport(items: [], unsaved: unsaved) }
        let sets = videoSets(for: workoutID)
        let items = recordings.enumerated().map { offset, clip in
            videoItem(clip, number: recordings.count - offset, sets: sets)
        }
        return WorkoutVideoReport(items: items, unsaved: unsaved)
    }

    func reportSummary(_ log: WorkoutLog) -> String {
        let videos = videoReport(for: log.id)
        let status = videos.summary
        guard !status.isEmpty else { return log.summary }
        var trainingOnly = log
        trainingOnly.capturedClips = nil
        return [trainingOnly.summary, status].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
