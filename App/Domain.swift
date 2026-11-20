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

    static func suggested(profile: Athlete, days: Set<Weekday>) -> Plan {
        let squat = profile.equipment == .dumbbell ? "哑铃杯式深蹲" : "徒手深蹲"
        let push = profile.equipment == .gym ? "器械推胸" : "斜面俯卧撑"
        let pull = profile.equipment == .gym ? "高位下拉" :
            (profile.equipment == .dumbbell ? "单臂哑铃划船" : "俯卧 Y 提拉")
        let hinge = profile.equipment == .bodyweight ? "臀桥" : "哑铃罗马尼亚硬拉"
        let count = profile.minutes <= 20 || profile.experience == .beginner ? 2 : 3
        let full = [squat, push, pull, hinge]
        let upper = [push, pull, "上举练习"]
        let lower = [squat, hinge, "提踵"]
        let useSplit = days.count >= 4 && profile.experience != .beginner
        let entries = Weekday.allCases.filter(days.contains).enumerated().map { index, day in
            let names = useSplit ? (index.isMultiple(of: 2) ? upper : lower) : full
            let label = useSplit ? (index.isMultiple(of: 2) ? "上肢训练" : "下肢训练") : "全身训练"
            let strengthFocus = profile.goal == .strength && profile.experience != .beginner
            let exercises = names.prefix(profile.minutes <= 20 ? 3 : 4).enumerated().map { index, name in
                Exercise(name: name, sets: count, reps: strengthFocus && index == 0 ? 6 : 8)
            }
            return (day, TrainingSession(name: label, exercises: exercises))
        }
        return Plan(fixed: Dictionary(uniqueKeysWithValues: entries), rotationDays: days)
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

struct SetRecord: Codable, Equatable, Identifiable {
    var id = UUID()
    let exercise: String
    let reps: Int
    let kilograms: Double?
}

struct WorkoutLog: Codable, Equatable, Identifiable {
    var id = UUID()
    let date: Date
    let name: String
    let sets: [SetRecord]
    let withinPlan: Bool

    var repetitions: Int { sets.reduce(0) { $0 + $1.reps } }
}

struct Post: Codable, Equatable, Identifiable {
    var id = UUID()
    let date: Date
    let text: String
    var workout: WorkoutLog?
}

struct MealOption: Identifiable {
    let id: String
    let meal: Meal
    let name: String
    let ingredients: String
    let price: Int
    let allergens: Set<String>
    let higherCarbOption: Bool
}

enum Menu {
    static let options: [MealOption] = [
        .init(id: "yogurt", meal: .breakfast, name: "原味酸奶燕麦碗", ingredients: "燕麦、原味酸奶、蓝莓", price: 19, allergens: ["乳制品"], higherCarbOption: false),
        .init(id: "egg", meal: .breakfast, name: "鸡蛋玉米早餐", ingredients: "鸡蛋、玉米、香蕉", price: 16, allergens: ["鸡蛋"], higherCarbOption: true),
        .init(id: "bean", meal: .breakfast, name: "豆浆燕麦套餐", ingredients: "无糖豆浆、燕麦、香蕉", price: 15, allergens: ["大豆"], higherCarbOption: true),
        .init(id: "chicken", meal: .lunch, name: "鸡腿饭配时蔬", ingredients: "去骨鸡腿、米饭、西兰花", price: 28, allergens: [], higherCarbOption: false),
        .init(id: "beef", meal: .lunch, name: "牛肉杂粮饭", ingredients: "牛肉、杂粮饭、胡萝卜", price: 34, allergens: [], higherCarbOption: true),
        .init(id: "tofu", meal: .lunch, name: "香菇豆腐饭", ingredients: "豆腐、香菇、米饭", price: 23, allergens: ["大豆"], higherCarbOption: false),
        .init(id: "fish", meal: .dinner, name: "清蒸鱼配南瓜和青菜", ingredients: "鱼、南瓜、时蔬", price: 32, allergens: ["鱼"], higherCarbOption: false),
        .init(id: "turkey", meal: .dinner, name: "鸡肉红薯饭", ingredients: "鸡肉、红薯、米饭、青菜", price: 29, allergens: [], higherCarbOption: true),
        .init(id: "lentil", meal: .dinner, name: "扁豆蔬菜饭", ingredients: "扁豆、米饭、时蔬", price: 24, allergens: [], higherCarbOption: false)
    ]

    static func ranked(_ meal: Meal, profile: Athlete, date: Date = .now) -> [MealOption] {
        let high = profile.highCarbDays.contains(Weekday.on(date))
        return options.filter {
            $0.meal == meal && $0.price <= profile.mealBudget && $0.allergens.isDisjoint(with: profile.exclusions)
        }.sorted {
            if high && $0.higherCarbOption != $1.higherCarbOption { return $0.higherCarbOption }
            if $0.price != $1.price { return $0.price < $1.price }
            return $0.id < $1.id
        }
    }
}
