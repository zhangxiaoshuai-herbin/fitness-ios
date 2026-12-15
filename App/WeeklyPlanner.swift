import Foundation

enum WeekSplit: String, CaseIterable, Codable, Identifiable {
    case balanced = "按经验安排"
    case fullBody = "每周三次全身"
    case pushPullLegs = "推拉腿分化"
    var id: Self { self }

    static func validated(_ request: WeekSplit, for profile: Athlete, days: Set<Weekday>) -> WeekSplit {
        switch request {
        case .balanced: return .balanced
        case .pushPullLegs:
            return days.count >= 5 && profile.experience != .beginner && profile.equipment != .bodyweight
                ? request : .balanced
        case .fullBody:
            let week = Weekday.allCases
            // Every nonadjacent triple in a seven-day cycle has gaps of 2, 2, 3.
            let possible = week.indices.contains { i in
                [0, 2, 4].allSatisfy { days.contains(week[(i + $0) % 7]) }
            }
            return possible ? request : .balanced
        }
    }

    static func preset(_ count: Int) -> Set<Weekday> {
        let days = [[], [2], [0,3], [0,2,4], [0,1,3,4], [0,1,3,4,5], [0,1,2,3,4,5], [0,1,2,3,4,5,6]]
        guard days.indices.contains(count) else { return [] }
        return Set(days[count].map { Weekday.allCases[$0] })
    }
}

extension Plan {
    static func suggested(profile: Athlete, days: Set<Weekday>, split requested: WeekSplit = .balanced) -> Plan {
        let week = Weekday.allCases
        let available = week.indices.filter { days.contains(week[$0]) }
        func distance(_ a: Int, _ b: Int) -> Int { min(abs(a-b), 7-abs(a-b)) }
        // Rank feasible schedules by session count, then how evenly repeat sessions are spaced.
        func separated(_ count: Int) -> [[Int]] {
            (0..<(1 << available.count)).compactMap { mask -> [Int]? in
                guard mask.nonzeroBitCount == count else { return nil }
                let group = available.enumerated().compactMap { mask & (1 << $0.offset) == 0 ? nil : $0.element }
                return group.indices.allSatisfy { i in group.dropFirst(i+1).allSatisfy { distance(group[i], $0) >= 2 } } ? group : nil
            }
        }
        let pairs = separated(2)
        let split = WeekSplit.validated(requested, for: profile, days: days)
        var labels: [Int: String] = [:]
        if split == .pushPullLegs {
            // In a five-day week, the upper and lower sessions complement the
            // three focused days. The cycle also separates repeats across Sunday.
            let sequence: [String] = available.count == 5
                ? ["上肢训练", "下肢训练", "推训练", "拉训练", "腿部训练"]
                : ["推训练", "拉训练", "腿部训练", "推训练", "拉训练", "腿部训练"]
            let training = available.count == 7 ? available.filter { $0 != 3 } : available
            labels = Dictionary(uniqueKeysWithValues: zip(training, sequence))
        } else if split == .fullBody {
            for day in separated(3).first ?? [] { labels[day] = "全身训练" }
        } else if profile.experience != .beginner && available.count >= 4 {
            var bestSpacing = 0
            for a in pairs {
                for b in pairs where Set(a).isDisjoint(with: b) {
                    let spacing = distance(a[0], a[1]) + distance(b[0], b[1])
                    if spacing > bestSpacing {
                        bestSpacing = spacing
                        labels = [a[0]: "上肢训练", a[1]: "上肢训练", b[0]: "下肢训练", b[1]: "下肢训练"]
                    }
                }
            }
        }
        if labels.isEmpty {
            let triples = profile.experience == .beginner ? [] : separated(3)
            if let triple = triples.first {
                for day in triple { labels[day] = "全身训练" }
            } else if let pair = pairs.max(by: { distance($0[0], $0[1]) < distance($1[0], $1[1]) }) {
                for day in pair { labels[day] = "全身训练" }
            } else if available.count == 2 {
                labels = [available[0]: "上肢训练", available[1]: "下肢训练"]
            } else if let day = available.first { labels[day] = "全身训练" }
        }
        let templates = SessionTemplates(profile: profile)
        var occurrences: [String: Int] = [:]
        let entries = available.map { index -> (Weekday, TrainingSession) in
            let day = week[index]
            guard let label = labels[index] else {
                let walk = Exercise(name: "轻松步行", sets: 1, reps: min(15, profile.minutes), timed: true)
                return (day, TrainingSession(name: "轻松活动", exercises: [walk]))
            }
            let second = occurrences[label, default: 0] % 2 == 1 ||
                (split == .pushPullLegs && available.count == 5 && ["推训练", "拉训练", "腿部训练"].contains(label))
            occurrences[label, default: 0] += 1
            return (day, TrainingSession(name: label, exercises: templates.exercises(label, second: second)))
        }
        return Plan(fixed: Dictionary(uniqueKeysWithValues: entries), rotationDays: days, suggestedSplit: split)
    }

    var loadSummary: String {
        let light = fixed.values.filter { !$0.exercises.isEmpty && $0.exercises.allSatisfy { $0.name == "轻松步行" && $0.unit == "分钟" } }.count
        let strength = fixed.values.filter { $0.exercises.contains { $0.unit == "次" } }.count
        let other = fixed.count - light - strength
        var parts = ["力量 \(strength) 天"]
        if light > 0 { parts.append("轻松活动 \(light) 天") }
        if other > 0 { parts.append("其他 \(other) 天") }
        parts.append("休息 \(7 - fixed.count) 天")
        return parts.joined(separator: " · ")
    }
}

private struct SessionTemplates {
    let profile: Athlete

    func exercises(_ title: String, second: Bool) -> [Exercise] {
        let experienced = profile.experience != .beginner
        let gym = profile.equipment == .gym
        let squat: String, press: String, row: String, hinge: String, shoulder: String, extra: String
        switch profile.equipment {
        case .bodyweight:
            squat = second ? "原地分腿蹲" : "徒手深蹲"
            press = experienced ? (second ? "节奏俯卧撑" : "俯卧撑") : (second ? "跪姿俯卧撑" : "斜面俯卧撑")
            row = second ? "俯卧W提拉" : "俯卧Y提拉"
            hinge = "臀桥"
            shoulder = "上举练习"
            extra = "肩胛俯卧撑"
        case .dumbbell:
            squat = second ? "反向箭步蹲" : "哑铃杯式深蹲"
            press = second ? "斜面俯卧撑" : "哑铃地板卧推"
            row = second ? "哑铃划船" : "单臂哑铃划船"
            hinge = "哑铃罗马尼亚硬拉"
            shoulder = "站姿哑铃推举"
            extra = "哑铃侧平举"
        case .gym:
            squat = second ? "哈克深蹲" : "腿举"
            press = second ? (experienced ? "杠铃卧推" : "哑铃地板卧推") : "器械推胸"
            row = second ? "坐姿绳索划船" : "高位下拉"
            hinge = second ? "哑铃罗马尼亚硬拉" : "坐姿腿弯举"
            shoulder = "坐姿哑铃推举"
            extra = "器械侧平举"
        }
        let names: [String]
        switch title {
        case "上肢训练": names = [press, row, shoulder, extra]
        case "下肢训练", "腿部训练":
            names = [squat, hinge, "站姿提踵", "臀桥" == hinge ? "侧卧抬腿" : "臀桥"]
        case "推训练": names = [press, shoulder, extra, gym ? "绳索下压" : "哑铃过顶臂屈伸"]
        case "拉训练": names = [row, gym ? (second ? "高位下拉" : "器械划船") : "俯身反向飞鸟",
                                 gym ? "绳索弯举" : "哑铃交替弯举", gym ? "直臂下压" : "锤式弯举"]
        default: names = [second ? hinge : squat, press, row, second ? squat : hinge]
        }
        let short = profile.minutes <= 20
        let sets = short || !experienced ? 2 : 3
        let focus = profile.goal == .strength && experienced
        var result = names.prefix(short ? 3 : 4).enumerated().map { index, name in
            Exercise(name: name, sets: sets, reps: focus && index == 0 ? 6 : 8)
        }
        if profile.goal == .fatLoss && profile.minutes >= 40 {
            result.append(Exercise(name: "轻松步行", sets: 1, reps: min(15, profile.minutes - 30), timed: true))
        }
        return result
    }
}
