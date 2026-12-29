import Foundation

enum Weekday: Int, CaseIterable, Codable, Identifiable {
    case monday = 2, tuesday, wednesday, thursday, friday, saturday, sunday = 1
    var id: Int { rawValue }
    var symbol: String { ["", "日", "一", "二", "三", "四", "五", "六"][rawValue] }
    var label: String { "周" + symbol }

    static func on(_ date: Date, calendar: Calendar = .current) -> Weekday {
        Weekday(rawValue: calendar.component(.weekday, from: date)) ?? .monday
    }
}

enum Goal: String, CaseIterable, Codable, Identifiable {
    case strength = "增肌增力", fatLoss = "体重管理", general = "保持健康"
    var id: Self { self }
}

enum Experience: String, CaseIterable, Codable, Identifiable {
    case beginner = "刚开始", regular = "有训练经验", advanced = "长期训练"
    var id: Self { self }
}

enum Equipment: String, CaseIterable, Codable, Identifiable {
    case bodyweight = "徒手", dumbbell = "哑铃", gym = "健身房"
    var id: Self { self }
}

enum Meal: String, CaseIterable, Codable, Identifiable {
    case breakfast = "早餐", lunch = "午餐", dinner = "晚餐"
    var id: Self { self }
    var icon: String {
        switch self {
        case .breakfast: "sunrise"
        case .lunch: "sun.max"
        case .dinner: "moon.stars"
        }
    }

    static func current(at date: Date = .now, calendar: Calendar = .current) -> Meal {
        switch calendar.component(.hour, from: date) {
        case ..<10: .breakfast
        case 10..<15: .lunch
        default: .dinner
        }
    }
}

struct Athlete: Codable, Equatable {
    var goal: Goal = .general
    var experience: Experience = .beginner
    var equipment: Equipment = .bodyweight
    var minutes = 30
    var height: Double?
    var weight: Double?
    var highCarbDays: Set<Weekday> = []
    var exclusions: Set<String> = []
    var mealBudget = 35
}

enum PlanMode: String, CaseIterable, Codable, Identifiable {
    case fixed = "固定星期", rotation = "按顺序轮转"
    var id: Self { self }
}

struct Exercise: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var sets = 3
    var reps = 8
    var kilograms: Double?
    var timed: Bool?
    var timeUnit: String?
    var unit: String { timed == true ? (timeUnit == "秒" ? "秒" : "分钟") : "次" }
}

struct TrainingSession: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var exercises: [Exercise] = []
}

struct Plan: Codable, Equatable {
    var mode: PlanMode = .fixed
    var fixed: [Weekday: TrainingSession] = [:]
    var rotation: [TrainingSession] = []
    var rotationDays: Set<Weekday> = [.monday, .wednesday, .friday]
    var cursor = 0
    var lastProgressDay: Date?
    var rotationDeferredDay: Date?

    var isEmpty: Bool { mode == .fixed ? fixed.isEmpty : rotation.isEmpty }
    var moved: [Date: Date] = [:]
    var suggestedSplit: WeekSplit?

    mutating func moveTrainingDay(from source: Weekday, to destination: Weekday) {
        guard source != destination, let session = fixed[source] else { return }
        fixed[source] = fixed[destination]
        fixed[destination] = session
    }

    // A recurring timetable edit can change where an existing one-off postponement belongs.
    mutating func preserveProgress(from saved: Plan, calendar: Calendar = .current) {
        guard mode == saved.mode else {
            moved = [:]
            cursor = 0
            lastProgressDay = nil
            rotationDeferredDay = nil
            return
        }
        if mode == .fixed {
            moved = saved.moved.filter { origin, destination in
                let from = Weekday.on(origin, calendar: calendar)
                let to = Weekday.on(destination, calendar: calendar)
                return fixed[from] != nil && fixed[from]?.id == saved.fixed[from]?.id &&
                    fixed[to]?.id == saved.fixed[to]?.id
            }
            return
        }
        lastProgressDay = saved.lastProgressDay
        rotationDeferredDay = saved.rotationDeferredDay
        cursor = 0
        guard !saved.rotation.isEmpty else { return }
        let start = max(0, saved.cursor) % saved.rotation.count
        for offset in saved.rotation.indices {
            let next = saved.rotation[(start + offset) % saved.rotation.count]
            if let index = rotation.firstIndex(where: { $0.id == next.id }) {
                cursor = index
                break
            }
        }
    }

    func session(
        on date: Date, today: Date = .now, calendar: Calendar = .current
    ) -> TrainingSession? {
        let day = calendar.startOfDay(for: date)
        let start = calendar.startOfDay(for: today)
        switch mode {
        case .fixed:
            if let origin = moved.first(where: { calendar.isDate($0.value, inSameDayAs: day) })?.key {
                return fixed[Weekday.on(origin, calendar: calendar)]
            }
            if moved.keys.contains(where: { calendar.isDate($0, inSameDayAs: day) }) { return nil }
            return fixed[Weekday.on(day, calendar: calendar)]
        case .rotation:
            guard !rotation.isEmpty, day >= start, rotationDays.contains(Weekday.on(day, calendar: calendar))
            else { return nil }
            let consumedToday = [lastProgressDay, rotationDeferredDay].compactMap { $0 }
                .contains { calendar.isDate($0, inSameDayAs: start) }
            if day == start && consumedToday { return nil }
            let offset = (calendar.dateComponents([.day], from: start, to: day).day ?? 0)
            let earlierDays = (0..<offset).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
                .filter { !(consumedToday && $0 == start) && rotationDays.contains(Weekday.on($0, calendar: calendar)) }
            return rotation[(max(0, cursor) + earlierDays.count) % rotation.count]
        }
    }

    mutating func advance(on date: Date, calendar: Calendar = .current) {
        if let lastProgressDay, calendar.isDate(lastProgressDay, inSameDayAs: date) { return }
        guard mode == .rotation, !rotation.isEmpty else { return }
        cursor = (max(0, cursor) + 1) % rotation.count
        lastProgressDay = calendar.startOfDay(for: date)
    }

    mutating func postpone(from date: Date, calendar: Calendar = .current) -> Date? {
        guard session(on: date, today: date, calendar: calendar) != nil else { return nil }
        let day = calendar.startOfDay(for: date)
        if mode == .rotation {
            guard let next = (1...7).compactMap({ calendar.date(byAdding: .day, value: $0, to: day) })
                .first(where: { rotationDays.contains(Weekday.on($0, calendar: calendar)) }) else { return nil }
            rotationDeferredDay = day
            return next
        }
        let origin = moved.first(where: { calendar.isDate($0.value, inSameDayAs: day) })?.key ?? day
        for offset in 1...14 {
            guard let candidate = calendar.date(byAdding: .day, value: offset, to: day) else { continue }
            if session(on: candidate, calendar: calendar) == nil && moved[candidate] == nil {
                moved[origin] = candidate
                return candidate
            }
        }
        return nil
    }
}

enum CaptureSource: String, CaseIterable, Identifiable, Codable {
    case phone = "手机三脚架", gym = "合作健身房", owned = "自购设备"
    var id: Self { self }
    var icon: String {
        switch self {
        case .phone: "iphone"
        case .gym: "qrcode.viewfinder"
        case .owned: "video"
        }
    }
}

struct TrainingClip: Codable, Equatable, Identifiable {
    var id = UUID()
    var date = Date.now
    let station: String
    var workoutID: UUID?
    var source: CaptureSource?
    var manualMovement: String?
    var canAnalyze: Bool { GymStation(rawValue: station)?.supportsAutomaticCounting == true }
    var review: MotionReview?
    var confirmedRepetitions: Int?
    var pendingAnalysis: ClipAnalysisSelection?
    var analysisFailure: ClipAnalysisFailure?
}

enum ClipAnalysisFailure: Codable, Equatable {
    case choosePerson
    case processing(ClipAnalysisSelection?)
    case poseUnavailable(ClipAnalysisSelection?)

    // Keep the error category and selected range only. Vision diagnostics
    // may contain device paths and should neither be persisted nor shown.
    static func isPoseUnavailable(_ error: Error) -> Bool {
        let issue = error as NSError
        return issue.domain == "com.apple.Vision" && issue.code == 9
    }

    var retrySelection: ClipAnalysisSelection? {
        switch self {
        case .processing(let selection), .poseUnavailable(let selection): selection
        case .choosePerson: nil
        }
    }

    var message: String {
        switch self {
        case .choosePerson: "无法确认上次选中的训练者，请重新点选本人。"
        case .poseUnavailable: "系统暂时无法启动人体识别。录像已保留，可以先手动核对次数，稍后再试。"
        case .processing(nil): "这段录像分析中断，请重新选择起点。"
        case .processing: "这段录像分析中断，可从上次选定的画面重试。"
        }
    }
}

/// A nil upper bound means the actual end of the file, including fractional seconds.
/// A new range leaves at least one second of usable samples after decoder rounding.
struct ClipWindow: Equatable {
    static let minimum = 1.25
    var start = 0.0
    var end: Double?

    func limit(duration: Double, frameTime: Double) -> Double? {
        guard duration.isFinite, start.isFinite, start >= 0, start < duration,
              frameTime.isFinite, frameTime >= 0, frameTime < duration else { return nil }
        guard let end else { return duration } // Also accept starts saved by older versions.
        guard end.isFinite, end <= duration, end - start >= Self.minimum, end - frameTime >= 1 else { return nil }
        return end
    }

    func lastStart(duration: Double) -> Double {
        max(0, floor(((end ?? duration) - Self.minimum) * 4) / 4)
    }

    func lastTick(duration: Double) -> Double { ceil(duration * 4) / 4 }

    mutating func setEnd(_ seconds: Double, duration: Double) {
        let value = max(start + Self.minimum, (seconds * 4).rounded() / 4)
        end = value < duration ? value : nil
    }
}

struct ClipAnalysisSelection: Codable, Equatable {
    let requestedTime: Double
    let frameTime: Double
    let torso: TorsoLocation
    var queuedAt = Date.now
    var requestedEnd: Double?
    // Only an explicit continuation may carry earlier evidence into a new run.
    var resumeAfter: Double?
    // Only the automatic opening check may mark a stationary setup.
    // This is not an identity or permission to select a future recording.
    var checkedSetup: Bool?

    var window: ClipWindow { ClipWindow(start: requestedTime, end: requestedEnd) }

    func selectedPerson(at time: Double, in association: PoseAssociation) -> Int? {
        guard abs(time - frameTime) <= 1.0 / 600 else { return nil }
        let matches = association.torsos.indices.filter { index in
            let candidate = association.torsos[index]
            return abs(candidate.span - torso.span) <= torso.span * 0.15
                && hypot(candidate.center.x - torso.center.x, candidate.center.y - torso.center.y) <= 0.015
        }
        guard matches.count == 1, let index = matches.first,
              association.isDistinct(index) else { return nil }
        return index
    }
}

enum TrackingStop: String, Codable {
    case personMissing, weakTrack, uncertainMatch, inconsistentArms, inconsistentLegs, frameGap

    var countsDisagree: Bool { self == .inconsistentArms || self == .inconsistentLegs }
    fileprivate var allowsReselection: Bool {
        self == .personMissing || self == .weakTrack || self == .uncertainMatch
    }

    var guidance: String {
        switch self {
        case .inconsistentArms: "画面里左右手臂的次数或时间对不上，请回看整组，自己核对次数。"
        case .inconsistentLegs: "左右膝识别出的次数或时间不一致，请回看整组录像核对次数。"
        case .personMissing: "画面中未能定位训练者。请回看到中断处，检查躯干是否被器械遮挡。"
        case .weakTrack: "画面跟踪置信度不足。请回看到中断处，检查光线、拍摄距离和镜头晃动。"
        case .uncertainMatch: "前后画面无法确认是同一人。请在人物轮廓分开、躯干清楚的位置重新选择。"
        case .frameGap: "录像画面在这里不连续。请回看断点，手动核对整组次数。"
        }
    }
}

/// The endpoints are the last accepted frame and the new, explicitly selected frame.
struct TrackingGap: Codable, Equatable {
    let start: Double
    let end: Double
    let reason: TrackingStop
}

enum FrameContinuity {
    case advance, repeated, gap

    static func check(previous: Double, requested: Double, actual: Double) -> Self {
        // At eight samples per second, allow a missed sample and timestamp rounding.
        guard actual.isFinite, requested.isFinite,
              max(actual, requested) - previous <= 0.26 else { return .gap }
        return actual > previous ? .advance : .repeated
    }
}

struct MotionReview: Codable, Equatable {
    let start: Double
    let end: Double
    let completions: [Double]
    let visibleSamples: Int
    let samples: Int
    let interrupted: Bool
    var processingSeconds: Double?
    var cycles: [ObservedCycle]?
    var stopReason: TrackingStop?
    var longestJointGap: Double?
    var longestJointGapStart: Double?

    var unconfirmedBendTime: Double?
    var requestedStart: Double?
    var requestedEnd: Double?
    var skippedRanges: [TrackingGap]?
    var sideViewCue: SideViewCue?
    var checkedSetup: Bool?

    var startsMidClip: Bool { (requestedStart ?? 0) > 0 || start > 0.25 }
    var hasTrackingGaps: Bool { skippedRanges?.isEmpty == false }
    var trackingGapRange: ClosedRange<Double>? {
        guard let gap = skippedRanges?.first, gap.start >= start, gap.start < gap.end, gap.end <= end else { return nil }
        return gap.start...gap.end
    }

    var jointGapRange: ClosedRange<Double>? {
        guard needsCoverageReview, let gap = longestJointGap, gap >= 0.375,
              let lower = longestJointGapStart, lower >= start, lower <= end, lower + gap <= end + 0.000_001 else { return nil }
        return lower...min(end, lower + gap)
    }

    var reviewLink: (label: String, time: Double) {
        if stopReason?.countsDisagree == true { return ("回看整组核对次数", 0) }
        if interrupted { return ("回看跟踪中断处", max(start, end - 1)) }
        if let gap = trackingGapRange { return ("回看未跟踪的片段", max(start, gap.lowerBound - 1)) }
        if let gap = jointGapRange { return ("回看关节不清处", max(start, gap.lowerBound - 1)) }
        if let time = unconfirmedBendTime { return ("回看未计入的弯曲", max(start, time - 1)) }
        return ("回看分析片段", start)
    }

    var needsCoverageReview: Bool {
        if hasTrackingGaps { return true }
        guard samples > 0, !interrupted else { return false }
        return unconfirmedBendTime != nil || Double(visibleSamples) / Double(samples) < 0.85 || (longestJointGap ?? 0) >= 0.375
    }

    func playbackStart(for index: Int) -> Double {
        guard completions.indices.contains(index) else { return start }
        let segmentStart = skippedRanges?.last(where: { $0.end <= completions[index] })?.end ?? start
        if let cycles, cycles.indices.contains(index), cycles[index].end == completions[index] {
            return max(segmentStart, cycles[index].start - 0.25)
        }
        return max(segmentStart, completions[index] - 1.5)
    }

    var bendHighlights: [RepBend] {
        guard hasUsableCoverage, !interrupted, stopReason == nil, !needsCoverageReview,
              let cycles, cycles.count == completions.count else { return [] }
        let valid = cycles.enumerated().compactMap { index, cycle -> RepBend? in
            guard let frame = cycle.bendFrame, frame.hasVisiblePoints,
                  (0...105).contains(frame.angle), cycle.end == completions[index],
                  start <= cycle.start, cycle.start <= frame.time, frame.time < cycle.end, cycle.end <= end else { return nil }
            return RepBend(index: index, frame: frame)
        }
        guard let first = valid.first else { return [] }
        // Compare only fully observed sets. The margin filters small changes in projected angle.
        if valid.count == cycles.count, let low = valid.min(by: { $0.frame.angle < $1.frame.angle }),
           let high = valid.max(by: { $0.frame.angle < $1.frame.angle }), high.frame.angle - low.frame.angle >= 15 {
            return [low, high].sorted { $0.index < $1.index }
        }
        return [first]
    }

    var validCycles: Bool {
        let observed = cycles ?? []
        guard observed.count == completions.count else { return false }
        var previous = start
        for (i, cycle) in observed.enumerated() {
            guard previous <= cycle.start, cycle.start < cycle.bent, cycle.bent < cycle.end,
                  cycle.end == completions[i], cycle.end <= end,
                  skippedRanges?.contains(where: { cycle.start < $0.end && cycle.end > $0.start }) != true
            else { return false }
            previous = cycle.end
        }
        return true
    }

    var tempo: RepTempo? {
        guard !hasTrackingGaps, hasUsableCoverage, let cycles, cycles.count >= 2, validCycles,
              start >= 0, end.isFinite, end >= start, visibleSamples <= samples else { return nil }
        return RepTempo(cycles: cycles)
    }

    // Incomplete tracking may still supply individual timestamps for manual playback,
    // but cannot support a comparison across repetitions.
    func comparableTempo(confirmed: Int?) -> RepTempo? {
        guard !interrupted, stopReason == nil, !needsCoverageReview,
              confirmed == nil || confirmed == completions.count else { return nil }
        return tempo
    }
    var hasUsableCoverage: Bool {
        let observed = (skippedRanges ?? []).reduce(end - start) { $0 - ($1.end - $1.start) }
        return observed >= 1 && samples > 0 && Double(visibleSamples)/Double(samples) >= 0.6
    }
    var headline: String {
        if stopReason == .inconsistentLegs { return "左右膝的往返对不上，本组待核对" }
        if stopReason == .inconsistentArms { return "左右手臂的往返对不上，本组待核对" }
        if hasTrackingGaps {
            let status = interrupted ? "跟踪再次中断" : "中间有未跟踪的片段"
            return completions.isEmpty ? status + "，整组次数待核对" :
                "可见片段记录 \(completions.count) 次，" + status + "，整组待核对"
        }
        if interrupted {
            guard hasUsableCoverage, !completions.isEmpty else { return "跟踪中断，本组次数待核对" }
            return "中断前确认 \(completions.count) 次完整往返"
        }
        guard hasUsableCoverage else { return "有效画面不足，建议回看录像" }
        if needsCoverageReview {
            return completions.isEmpty ? "关节画面有缺失，本组次数待核对" : "可见片段确认 \(completions.count) 次，整组待核对"
        }
        if requestedEnd != nil {
            return completions.isEmpty ? "选段内未识别到完整往返，整组待核对" : "选段内识别到 \(completions.count) 次，整组待核对"
        }
        if startsMidClip {
            return completions.isEmpty ? "选定起点之后未识别到完整往返" : "选定起点之后识别到 \(completions.count) 次，片头待核对"
        }
        return completions.isEmpty ? "所选片段未识别到完整往返" : "所选片段识别到 \(completions.count) 次完整往返"
    }
}

extension MotionReview {
    // Both readers use the first frame *after* the requested quarter-second tick.
    // A failed seed in a fixed crop can produce a review with zero accepted samples.
    var nextTrackingStart: Double { (floor(end * 4) + 1) / 4 }

    private var validTrackingSegment: Bool {
        guard start.isFinite, end.isFinite, start >= 0, end >= start, samples > 0,
              visibleSamples >= completions.count, visibleSamples <= samples,
              interrupted == (stopReason != nil), validCycles else { return false }
        if let requestedStart, !(requestedStart >= 0 && requestedStart <= start + 1.0 / 600) { return false }
        if let requestedEnd, !requestedEnd.isFinite || end >= requestedEnd { return false }
        var previous = start
        for gap in skippedRanges ?? [] {
            guard previous <= gap.start, gap.start < gap.end, gap.end <= end,
                  gap.reason.allowsReselection else { return false }
            previous = gap.end
        }
        return true
    }

    var canResumeTracking: Bool {
        guard stopReason?.allowsReselection == true, validTrackingSegment,
              nextTrackingStart.isFinite, nextTrackingStart > end else { return false }
        return requestedEnd.map { $0 - nextTrackingStart >= ClipWindow.minimum } ?? true
    }

    func acceptsContinuation(_ selection: ClipAnalysisSelection) -> Bool {
        let tick = selection.requestedTime, frame = selection.frameTime
        guard canResumeTracking, selection.resumeAfter == end, selection.requestedEnd == requestedEnd,
              tick.isFinite, tick >= nextTrackingStart, (tick * 4).rounded() == tick * 4,
              frame.isFinite, frame > end, frame >= tick - 1.0 / 600, frame <= tick + 0.08 + 1.0 / 600
        else { return false }
        guard let limit = requestedEnd else { return true }
        return selection.window.limit(duration: limit, frameTime: frame) != nil
    }

    /// Count only cycles built independently on either side of the skipped interval.
    /// The tail's stop determines whether the user can select yet another segment.
    func continuing(with next: MotionReview, selection: ClipAnalysisSelection) -> MotionReview? {
        guard acceptsContinuation(selection), let reason = stopReason,
              next.validTrackingSegment, !next.hasTrackingGaps, next.end > next.start,
              next.stopReason?.countsDisagree != true,
              next.requestedStart == selection.requestedTime, next.requestedEnd == requestedEnd,
              next.start > end, abs(next.start - selection.frameTime) <= 1.0 / 600,
              samples <= Int.max - next.samples else { return nil }
        let gap = TrackingGap(start: end, end: next.start, reason: reason)
        let longer = (next.longestJointGap ?? 0) > (longestJointGap ?? 0) ? next : self
        var total: Double?
        if let before = processingSeconds, let after = next.processingSeconds,
           before >= 0, after >= 0, (before + after).isFinite { total = before + after }
        return MotionReview(start: start, end: next.end, completions: completions + next.completions,
                            visibleSamples: visibleSamples + next.visibleSamples, samples: samples + next.samples,
                            interrupted: next.interrupted, processingSeconds: total,
                            cycles: (cycles ?? []) + (next.cycles ?? []), stopReason: next.stopReason,
                            longestJointGap: longer.longestJointGap, longestJointGapStart: longer.longestJointGapStart,
                            unconfirmedBendTime: unconfirmedBendTime ?? next.unconfirmedBendTime,
                            requestedStart: requestedStart, requestedEnd: requestedEnd,
                            skippedRanges: (skippedRanges ?? []) + [gap])
    }
}

struct RepTempo {
    let cycles: [ObservedCycle]
    let durations: [Double]
    let median: Double
    let shortestIndex: Int
    let longestIndex: Int
    var shortest: Double { durations[shortestIndex] }
    var longest: Double { durations[longestIndex] }
    var spread: Double { longest - shortest }

    fileprivate init(cycles: [ObservedCycle]) {
        self.cycles = cycles
        let values = cycles.map { $0.end - $0.start }
        durations = values
        let sorted = values.sorted()
        let middle = sorted.count / 2
        median = sorted.count.isMultiple(of: 2) ? (sorted[middle-1] + sorted[middle]) / 2 : sorted[middle]
        shortestIndex = values.firstIndex(of: sorted[0]) ?? 0
        longestIndex = values.firstIndex(of: sorted[sorted.count-1]) ?? 0
    }

    // A display rule, not a confidence interval. Move each duration
    // by one sample in opposite directions before comparing them.
    static let sampleInterval = 0.125
    enum Difference { case clear, close, uncertain }

    static func difference(_ lhs: Double, _ rhs: Double) -> Difference {
        let fast = min(lhs, rhs)
        let delta = abs(lhs - rhs)
        func threshold(_ value: Double) -> Double { max(0.45, value * 0.25) }
        let epsilon = 0.000_001
        if delta - 2 * sampleInterval >= threshold(fast + sampleInterval) - epsilon { return .clear }
        if delta + 2 * sampleInterval < threshold(fast - sampleInterval) - epsilon { return .close }
        return .uncertain
    }

    var difference: Difference { Self.difference(shortest, longest) }
    var showsContrast: Bool { difference == .clear }

    // At least two complete cycles with no tracking gaps.
    var meanReturnInterval: Double {
        (cycles[cycles.count - 1].end - cycles[0].end) / Double(cycles.count - 1)
    }
    var summary: String {
        switch difference {
        case .clear:
            return "第 \(longestIndex + 1) 次比第 \(shortestIndex + 1) 次多用约 " +
                String(format: "%.1f", spread) + " 秒"
        case .close:
            return "这 \(cycles.count) 次往返用时接近"
        case .uncertain:
            let interval = meanReturnInterval.formatted(.number.precision(.fractionLength(0...1)))
            return "平均每隔约 \(interval) 秒回位一次，含中间休息"
        }
    }
}

// Positions are in image pixels so portrait and landscape footage use the
// same angular geometry. Degenerate joint pairs carry no angle evidence.
enum JointGeometry {
    static func angle(from a: CGPoint, through joint: CGPoint, to b: CGPoint) -> Double? {
        let ax = Double(a.x - joint.x), ay = Double(a.y - joint.y)
        let bx = Double(b.x - joint.x), by = Double(b.y - joint.y)
        let length = hypot(ax, ay) * hypot(bx, by)
        guard length.isFinite, length > 1 else { return nil }
        let cosine: Double = max(-1.0, min(1.0, (ax * bx + ay * by) / length))
        return acos(cosine) * 180.0 / Double.pi
    }
}

// Angles describe an observable bend-and-return cycle, not a grade for technique.
struct ObservedCycle: Codable, Equatable {
    let start: Double
    let bent: Double
    var end: Double
    var bendFrame: BendFrame?

    // A shared boundary at full extension is not a shared movement.
    fileprivate func overlaps(_ other: Self) -> Bool {
        max(start, other.start) < min(end, other.end)
    }
}

struct LimbSample {
    let angle: Double
    let score: Double
    // Normalized to the displayed video frame, with the origin at the upper left.
    var points: [CGPoint] = []
}

struct RepBend: Identifiable {
    let index: Int
    let frame: BendFrame
    var id: Int { index }
}

struct BendFrame: Codable, Equatable {
    let time: Double
    let angle: Double
    let points: [CGPoint]
    var requestedTime: Double?
    var hasVisiblePoints: Bool {
        points.count == 3 && points.allSatisfy { (0...1).contains($0.x) && (0...1).contains($0.y) }
    }
}

private struct BendObservation {
    private var recent: [BendFrame] = []
    private var best: BendFrame?
    private var lowest = Double.infinity
    private var uncertain = false

    mutating func observe(_ sample: LimbSample?, at time: Double, requestedTime: Double?) {
        guard let sample else { uncertain = true; return }
        guard sample.angle <= 115 else { recent.removeAll(keepingCapacity: true); return }
        lowest = min(lowest, sample.angle)
        let frame = BendFrame(time: time, angle: sample.angle, points: sample.points, requestedTime: requestedTime)
        guard sample.score >= 0.4, frame.hasVisiblePoints else { uncertain = true; return }
        if let last = recent.last, time <= last.time || time - last.time > 0.26 { uncertain = true }
        recent.append(frame)
        if recent.count > 3 { recent.removeFirst() }
        guard recent.count == 3 else { return }
        let ordered = recent.sorted { $0.angle < $1.angle }
        let middle = ordered[1]
        if ordered[2].angle - ordered[0].angle <= 18, middle.angle < (best?.angle ?? .infinity) {
            best = middle
        }
    }

    var representative: BendFrame? {
        guard !uncertain, let best, best.angle <= 105, best.angle - lowest <= 8 else { return nil }
        return best
    }
}

struct MovementCycle {
    private enum Phase { case seekingExtension, extended, flexed }
    private var phase = Phase.seekingExtension
    private var bentAt = 0.0
    private var extendedAt = 0.0
    private var previousNearBend: Double?
    private var supportedBend = false
    private(set) var unconfirmedBendTime: Double?
    private(set) var lastCompletion: ObservedCycle?
    mutating func add(angle: Double?, at time: Double) -> Bool {
        lastCompletion = nil
        guard let angle, angle.isFinite, time.isFinite else {
            phase = .seekingExtension
            previousNearBend = nil
            return false
        }
        let previous = previousNearBend
        previousNearBend = angle <= 115 ? time : nil
        switch phase {
        case .seekingExtension:
            if angle >= 150 { phase = .extended; extendedAt = time }
        case .extended:
            if angle >= 150 { extendedAt = time }
            if angle <= 105 {
                phase = .flexed
                bentAt = time
                supportedBend = previous.map { time > $0 && time - $0 <= 0.26 } ?? false
            }
        case .flexed:
            // The joint must approach or stay near the limit on another frame.
            // A single low outlier then a slow return to extension is not enough.
            if angle <= 115, time > bentAt, time - bentAt <= 0.26 { supportedBend = true }
            if !supportedBend, angle <= 105, time - bentAt > 0.26 {
                bentAt = time
                supportedBend = previous.map { time > $0 && time - $0 <= 0.26 } ?? false
            }
            if angle >= 150 {
                phase = .extended
                if time - bentAt >= 0.2 {
                    if supportedBend {
                        lastCompletion = ObservedCycle(start: extendedAt, bent: bentAt, end: time)
                    } else if unconfirmedBendTime == nil { unconfirmedBendTime = bentAt }
                }
                extendedAt = time
                return lastCompletion != nil
            }
        }
        return false
    }
}

/// Each side has its own cycle state. Visibility across the observed interval
/// decides which track supplies the report, independently of its rep count.
struct JointCycleTrack {
    private var counter = MovementCycle()
    var unconfirmedBendTime: Double? { counter.unconfirmedBendTime }
    private var bend = BendObservation()
    private(set) var cycles: [ObservedCycle] = []
    private(set) var visible = 0
    private var confidenceSum = 0.0
    private var previousTime: Double?
    private var lastVisible: Double?
    private var lastAngle: Double?
    private var jointMissing = false
    private var missingTimes: [Double] = []
    private var bentTimes: [Double] = []
    private(set) var longestGap = 0.0
    private(set) var longestGapStart: Double?
    private var returnOnset: Double?
    private var returnPeak = 0.0

    mutating func add(_ value: LimbSample?, at time: Double, requestedTime: Double? = nil) {
        bend.observe(value, at: time, requestedTime: requestedTime)
        if let value {
            if jointMissing {
                // Retain an already observed phase across a single sample only
                // when the same side is still visibly in that same end position.
                let samePhase = lastAngle.map { ($0 <= 105 && value.angle <= 105) || ($0 >= 150 && value.angle >= 150) } ?? false
                if !samePhase || time - (lastVisible ?? time) > 0.26 {
                    _ = counter.add(angle: nil, at: time)
                }
                jointMissing = false
            }
            visible += 1
            if value.angle <= 105 { bentTimes.append(time) }
            confidenceSum += value.score
            lastVisible = time
            lastAngle = value.angle
        } else {
            missingTimes.append(time)
            let start = lastVisible ?? previousTime ?? time
            lastVisible = start
            if time - start > longestGap {
                longestGap = time - start
                longestGapStart = start
            }
            jointMissing = true
            returnOnset = nil
            previousTime = time
            return
        }
        previousTime = time
        // The first extension threshold marks entry into the return, not always
        // the end of the movement. Refine the playback timestamp on this same side.
        if let onset = returnOnset {
            if let value, time - onset <= 0.375, value.angle >= returnPeak - 3 {
                if value.angle > returnPeak + 2, !cycles.isEmpty {
                    cycles[cycles.count-1].end = time
                    returnPeak = value.angle
                }
            } else { returnOnset = nil }
        }
        if counter.add(angle: value?.angle, at: time), var cycle = counter.lastCompletion {
            cycle.bendFrame = bend.representative
            cycles.append(cycle)
            returnOnset = time
            returnPeak = value?.angle ?? 180
        }
        if let value, value.angle >= 150 { bend = BendObservation() }
    }

    func preferred(over other: Self) -> Bool {
        if visible != other.visible { return visible > other.visible }
        return confidenceSum >= other.confidenceSum
    }

    // An obscured far-side joint cannot contradict a complete near-side cycle.
    // Match the two sides in order. Each opposing cycle can explain at most one return.
    func explainsExtraCycles(comparedWith other: Self) -> Bool {
        guard cycles.count > other.cycles.count else { return false }
        var pending = other.cycles[...]
        for cycle in cycles {
            if let opposite = pending.first, cycle.overlaps(opposite) {
                pending = pending.dropFirst()
            } else {
                let interval = cycle.start...cycle.end
                guard other.missingTimes.contains(where: interval.contains),
                      other.bentTimes.contains(where: interval.contains) else { return false }
            }
        }
        return pending.isEmpty
    }
}

struct BilateralMovementTrack {
    private var left = JointCycleTrack()
    private var right = JointCycleTrack()

    mutating func add(left lhs: LimbSample?, right rhs: LimbSample?, at time: Double, requestedTime: Double? = nil) {
        left.add(lhs, at: time, requestedTime: requestedTime)
        right.add(rhs, at: time, requestedTime: requestedTime)
    }

    func review(start: Double, end: Double, samples: Int, stop: TrackingStop?,
                processingSeconds: Double, usesKnee: Bool = false) -> MotionReview {
        let preferLeft = left.preferred(over: right)
        let side = preferLeft ? left : right
        let other = preferLeft ? right : left
        let countConflict = samples >= 8 && min(left.visible, right.visible) >= Int(ceil(Double(samples) * 0.9))
            && left.cycles.count != right.cycles.count && !side.explainsExtraCycles(comparedWith: other)
        // Every supported automatic template expects a simultaneous bilateral
        // movement. Two clear returns at different times cannot corroborate
        // one another. Slight timing offsets and a hidden side remain valid.
        let timingConflict = left.cycles.count == right.cycles.count &&
            zip(left.cycles, right.cycles).contains { lhs, rhs in !lhs.overlaps(rhs) }
        let conflicting = countConflict || timingConflict
        let reason = stop ?? (conflicting ? (usesKnee ? TrackingStop.inconsistentLegs : .inconsistentArms) : nil)
        let cycles = conflicting ? [] : side.cycles
        return MotionReview(start: start, end: end, completions: cycles.map(\.end),
                            visibleSamples: side.visible, samples: samples, interrupted: reason != nil,
                            processingSeconds: processingSeconds, cycles: cycles, stopReason: reason,
                            longestJointGap: side.longestGap, longestJointGapStart: side.longestGapStart,
                            unconfirmedBendTime: side.unconfirmedBendTime)
    }
}

struct TorsoLocation: Codable, Equatable {
    let center: CGPoint
    let span: Double

    private func canReach(_ other: Self, distance: Double) -> Bool {
        span > 0 && other.span / span >= 0.70 && other.span / span <= 1.43 &&
            distance <= max(0.025, min(0.11, span * 0.48))
    }

    // Only compare samples in the same fixed camera view. The radial reach
    // above allows vertical travel during a rep. A sharp sideways move can
    // transfer the track to a different lifter even inside that radius.
    // Use this as a veto after matching, never to prune a competing torso.
    func changesLane(to other: Self, width: Int, height: Int) -> Bool {
        guard width > 0, height > 0, span.isFinite, other.span.isFinite,
              span > 0, other.span > 0, center.x.isFinite, other.center.x.isFinite else { return true }
        let viewLimit = 0.065 * Double(max(width, height)) / Double(width)
        let bodyLimit = max(0.025, 0.34 * min(span, other.span))
        return abs(center.x - other.center.x) >= min(viewLimit, bodyLimit)
    }

    func uniqueMatch(in candidates: [TorsoLocation]) -> Int? {
        var match: Int?
        for (index, other) in candidates.enumerated() {
            let distance = hypot(other.center.x - center.x, other.center.y - center.y)
            let forward = canReach(other, distance: distance)
            let reverse = other.canReach(self, distance: distance)
            // A larger torso can cover more ground between samples. A match in
            // either direction creates ambiguity, but tracking requires both.
            guard forward || reverse else { continue }
            guard forward, reverse, match == nil else { return nil }
            match = index
        }
        return match
    }
}

// Require a unique match in both directions. If a bystander from the preceding
// frame could also map to this torso, the tracking rectangle alone is insufficient.
struct PoseAssociation {
    let torsos: [TorsoLocation]
    let boxes: [CGRect]

    // Detection order can change whenever Vision re-reads the image. Numbers
    // describe only the current preview, never a persistent identity.
    var previewOrder: [Int] {
        torsos.indices.sorted { left, right in
            let a = torsos[left].center, b = torsos[right].center
            if a.x != b.x { return a.x < b.x }
            if a.y != b.y { return a.y > b.y }
            return left < right
        }
    }

    func isDistinct(_ index: Int) -> Bool {
        guard boxes.count == torsos.count, boxes.indices.contains(index) else { return false }
        let target = boxes[index]
        guard !target.isEmpty else { return false }
        return !boxes.indices.contains { other in
            guard other != index else { return false }
            let region = boxes[other]
            let overlap = target.intersection(region)
            guard !overlap.isNull, !overlap.isEmpty else { return false }
            let smallerArea = min(target.width * target.height, region.width * region.height)
            return overlap.width * overlap.height >= 0.45 * smallerArea
        }
    }

    func successor(of index: Int, in next: PoseAssociation, tracked: CGRect) -> Int? {
        guard isDistinct(index),
              let candidate = torsos[index].uniqueMatch(in: next.torsos),
              next.isDistinct(candidate),
              next.torsos[candidate].uniqueMatch(in: torsos) == index,
              tracked.contains(next.torsos[candidate].center),
              !next.torsos.indices.contains(where: { $0 != candidate && tracked.contains(next.torsos[$0].center) })
        else { return nil }
        return candidate
    }
}

struct SetRecord: Codable, Equatable, Identifiable {
    var id = UUID()
    let exercise: String
    let reps: Int
    let kilograms: Double?
    var timed: Bool?
    var timeUnit: String?
    var videoClipID: UUID?
    var unit: String { timed == true ? (timeUnit == "秒" ? "秒" : "分钟") : "次" }
}

struct WorkoutDraft: Codable, Equatable, Identifiable {
    let id: UUID
    let startedAt: Date
    var session: TrainingSession
    let withinPlan: Bool
    var sets: [SetRecord] = []
    var exerciseIndex = 0
    var restEndsAt: Date?
    var plannedExercises: [Exercise]?
    var referenceDate: Date?
}

struct WorkoutLog: Codable, Equatable, Identifiable {
    var id = UUID()
    let date: Date
    let name: String
    var sets: [SetRecord]
    let withinPlan: Bool
    var capturedClips: Int?
    var finishedAt: Date?
    // nil is a legacy workout. An empty list means no meals remained when it ended.
    var remainingMeals: [Meal]?
    var plannedExercises: [Exercise]?
    var referenceDate: Date?

    var repeatSession: TrainingSession? {
        guard !sets.isEmpty else { return nil }
        var exercises: [Exercise] = []
        for set in sets {
            guard !set.exercise.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  (1...3600).contains(set.reps),
                  set.kilograms.map({ (0...1000).contains($0) }) ?? true else { return nil }
            let weight = set.unit == "次" ? set.kilograms : nil
            if let last = exercises.indices.last, exercises[last].name == set.exercise,
               exercises[last].unit == set.unit, exercises[last].reps == set.reps,
               exercises[last].kilograms == weight {
                exercises[last].sets += 1
            } else {
                exercises.append(Exercise(name: set.exercise, sets: 1, reps: set.reps, kilograms: weight,
                                          timed: set.timed, timeUnit: set.timeUnit))
            }
        }
        return TrainingSession(name: name, exercises: exercises)
    }

    var repetitions: Int { sets.filter { $0.timed != true }.reduce(0) { $0 + $1.reps } }
    var activityMinutes: Int { sets.filter { $0.unit == "分钟" }.reduce(0) { $0 + $1.reps } }
    var activitySeconds: Int { sets.filter { $0.unit == "秒" }.reduce(0) { $0 + $1.reps } }
    var weightedVolume: Double { sets.filter { $0.unit == "次" }.reduce(0) { $0 + Double($1.reps) * ($1.kilograms ?? 0) } }
    var summary: String {
        var parts: [String] = []
        if !sets.isEmpty { parts.append("\(sets.count) 组") }
        if repetitions > 0 { parts.append("\(repetitions) 次") }
        if activityMinutes > 0 { parts.append("\(activityMinutes) 分钟") }
        if activitySeconds > 0 { parts.append("\(activitySeconds) 秒") }
        if let count = capturedClips, count > 0 { parts.append("录制 \(count) 段") }
        return parts.joined(separator: " · ")
    }
}

struct Post: Codable, Equatable, Identifiable {
    var id = UUID()
    let date: Date
    let text: String
    var workout: WorkoutLog?
    var hasPhoto: Bool?
}

struct MealOption: Codable, Identifiable {
    struct Protein: Codable {
        let source: String
        let portionGrams: Int
        let gramsPer100: Double
        let fdcID: Int
        var estimatedGrams: Int { Int((Double(portionGrams) * gramsPer100 / 100).rounded()) }
        var label: String { "\(source)约含 \(estimatedGrams) 克蛋白质" }
    }

    let id: String
    let meal: Meal
    let name: String
    let ingredients: String
    let price: Int
    let allergens: Set<String>
    let higherCarbOption: Bool
    let deliveryKeyword: String
    let protein: Protein
}

enum Menu {
    // USDA FoodData Central, SR Legacy, April 2018.
    static let nutritionReference = URL(string: "https://fdc.nal.usda.gov/download-datasets/")!
    static let options: [MealOption] = {
        guard let url = Bundle.main.url(forResource: "MealCatalog", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([MealOption].self, from: data)) ?? []
    }()

    static func ranked(_ meal: Meal, profile: Athlete, date: Date = .now, afterWorkout: Bool = false,
                       recent: [String: Int] = [:], hasShop: (MealOption) -> Bool = { _ in false }) -> [MealOption] {
        let high = profile.highCarbDays.contains(Weekday.on(date))
        return options.filter {
            $0.meal == meal && $0.price <= profile.mealBudget && $0.allergens.isDisjoint(with: profile.exclusions)
        }.sorted {
            if high && $0.higherCarbOption != $1.higherCarbOption { return $0.higherCarbOption }
            let leftHasShop = hasShop($0), rightHasShop = hasShop($1)
            if leftHasShop != rightHasShop { return leftHasShop }
            let left = recent[$0.name, default: 0], right = recent[$1.name, default: 0]
            if left != right { return left < right }
            if afterWorkout && $0.protein.estimatedGrams != $1.protein.estimatedGrams {
                return $0.protein.estimatedGrams > $1.protein.estimatedGrams
            }
            if $0.price != $1.price { return $0.price < $1.price }
            return $0.id < $1.id
        }
    }
}
