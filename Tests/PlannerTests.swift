import XCTest
@testable import Fitness

final class PlannerTests: XCTestCase {
    func testBundledLibrarySearchUnitsAndLoggedVolume() throws {
        let moves = LibraryMovement.all
        XCTAssertGreaterThanOrEqual(moves.count, 520)
        XCTAssertEqual(moves.first { $0.matches("山羊挺身") }?.name, "罗马椅背伸")
        XCTAssertEqual(moves.first { $0.matches("sled push") }?.exercise.unit, "秒")
        XCTAssertEqual(Set(moves.map { LibraryMovement.nameKey($0.name) }).count, moves.count)
        XCTAssertEqual(Set(moves.map(\.area)).count, 9)
        XCTAssertEqual(moves.first { $0.matches("钟摆深蹲") }?.name, "摆式深蹲")
        XCTAssertEqual(moves.first { $0.matches("空击") }?.exercise.unit, "分钟")
        let pulldown = try XCTUnwrap(moves.first { $0.name == "高位下拉" })
        XCTAssertTrue(pulldown.matches("LAT pulldown"))
        XCTAssertEqual(moves.first { $0.name == "平板支撑" }?.exercise.unit, "秒")
        XCTAssertEqual(moves.first { $0.matches("TRX row") }?.name, "悬挂划船")
        XCTAssertEqual(moves.first { $0.matches("skierg") }?.exercise.unit, "分钟")
        XCTAssertEqual(moves.first { $0.name == "熊爬" }?.exercise.unit, "秒")
        let records = [SetRecord(exercise: "杠铃背蹲", reps: 6, kilograms: 40),
                       SetRecord(exercise: "平板支撑", reps: 30, kilograms: nil, timed: true, timeUnit: "秒"),
                       SetRecord(exercise: "轻松步行", reps: 12, kilograms: nil, timed: true)]
        let log = WorkoutLog(date: Date(), name: "自由训练", sets: records, withinPlan: false)
        XCTAssertEqual(log.weightedVolume, 240)
        XCTAssertEqual(log.activityMinutes, 12)
        XCTAssertEqual(log.activitySeconds, 30)
    }

    func testExpandedLibraryFindsGymEquipmentAndRanksExactNamesFirst() {
        let moves = LibraryMovement.all
        XCTAssertEqual(LibraryMovement.ranked(Array(moves.reversed()), query: "哑铃卧推").first?.name, "哑铃卧推")
        XCTAssertEqual(LibraryMovement.ranked(moves, query: "Ｖ 把划船").first?.name, "对握坐姿绳索划船")
        XCTAssertEqual(LibraryMovement.ranked(moves, query: "ＮＯＲＤＩＣ－ＣＵＲＬ").first?.name, "北欧腿弯举")
        XCTAssertEqual(LibraryMovement.ranked(moves, query: "bar hang").first?.exercise.unit, "秒")
        XCTAssertEqual(LibraryMovement.ranked(moves, query: "卧式单车").first?.exercise.unit, "分钟")
        let vSquat = LibraryMovement.ranked(moves, query: "Ｖ蹲机").first
        XCTAssertEqual(vSquat?.name, "V蹲机深蹲")
        XCTAssertEqual(vSquat?.gear, "固定器械")
        XCTAssertEqual(vSquat?.exercise.unit, "次")
        XCTAssertEqual(LibraryMovement.ranked(moves, query: "RKC plank").first?.exercise.unit, "秒")
        XCTAssertEqual(LibraryMovement.ranked(moves, query: "公路骑行").first?.exercise.unit, "分钟")
        XCTAssertEqual(LibraryMovement.ranked(moves, query: "４５°腿举").first?.name, "腿举")
        XCTAssertEqual(LibraryMovement.ranked(moves, query: "六角杠硬拉").first?.name, "陷阱杠硬拉")
        XCTAssertEqual(LibraryMovement.ranked(moves, query: "辅助器下压").first?.name, "辅助双杠臂屈伸")
        XCTAssertEqual(LibraryMovement.ranked(moves, query: "坐姿下压机").first?.name, "坐姿臂屈伸下压")
        XCTAssertEqual(LibraryMovement.ranked(moves, query: "史密斯臀桥").first?.name, "史密斯臀桥")
        XCTAssertEqual(LibraryMovement.ranked(moves, query: "bear hover").first?.exercise.unit, "秒")
        XCTAssertEqual(LibraryMovement.ranked(moves, query: "spin bike intervals").first?.exercise.unit, "分钟")
    }
    func testMuscleAndEquipmentSearchWithExistingPersonalMovements() throws {
        let moves = LibraryMovement.all
        let rearShoulder = LibraryMovement.ranked(moves, query: "肩后束 哑铃")
        XCTAssertTrue(rearShoulder.contains { $0.name == "胸托哑铃反向飞鸟" })
        XCTAssertFalse(rearShoulder.contains { $0.name == "哑铃前平举" })
        let chest = LibraryMovement.ranked(moves, query: "胸上沿 杠铃")
        XCTAssertEqual(chest.first?.focus, "胸大肌锁骨部")
        XCTAssertTrue(moves.contains { $0.name == "俯卧腿弯举" && $0.matches("大腿后侧 固定器械") })
        XCTAssertTrue(moves.contains { $0.name == "杠铃罗马尼亚硬拉" && $0.matches("腘绳肌 臀大肌") })
        let oldData = Data(#"{"name":"自选动作","area":"背部","gear":"绳索","aliases":"","cue":"","unit":"次"}"#.utf8)
        let personal = try JSONDecoder().decode(LibraryMovement.self, from: oldData)
        XCTAssertNil(personal.focus)
        XCTAssertTrue(personal.matches("自选动作"))
    }

    func testRepRequiresACompleteCycleAndDoesNotBridgeMissingJoints() {
        var cycle = MovementCycle()
        let angles: [Double?] = [80, 160, 95, nil, 160, 95, 98, 158, 161]
        let counted = angles.enumerated().compactMap { index, angle in
            cycle.add(angle: angle, at: Double(index)/4) ? index : nil
        }
        XCTAssertEqual(counted, [7])
    }

    func testTargetMatchStopsAtCrossingsOrLostScale() {
        let target = TorsoLocation(center: CGPoint(x: 0.4, y: 0.5), span: 0.25)
        let near = TorsoLocation(center: CGPoint(x: 0.42, y: 0.49), span: 0.24)
        let far = TorsoLocation(center: CGPoint(x: 0.75, y: 0.5), span: 0.25)
        let distant = TorsoLocation(center: near.center, span: 0.10)
        XCTAssertEqual(target.uniqueMatch(in: [far, near]), 1)
        XCTAssertNil(target.uniqueMatch(in: [near, target]))
        XCTAssertNil(target.uniqueMatch(in: [distant, far]))
        XCTAssertNil(target.uniqueMatch(in: []))
    }
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        return value
    }

    private func date(_ day: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: 13))!
    }

    func testBeginnerCanGetTwoShortTrainingDays() throws {
        var athlete = Athlete()
        athlete.minutes = 20
        let plan = Plan.suggested(profile: athlete, days: [.monday, .thursday])
        XCTAssertEqual(Set(plan.fixed.keys), [.monday, .thursday])
        let workout = try XCTUnwrap(plan.session(on: date(23), today: date(23), calendar: calendar))
        XCTAssertEqual(workout.name, "全身训练")
        XCTAssertEqual(workout.exercises.count, 3)
        XCTAssertTrue(workout.exercises.allSatisfy { $0.sets == 2 })
        XCTAssertNil(plan.session(on: date(24), today: date(23), calendar: calendar))
    }

    func testFixedPostponementRetainsSessionAndDoesNotMoveTheWholeWeek() {
        let chest = TrainingSession(name: "胸日")
        let legs = TrainingSession(name: "腿日")
        var plan = Plan(fixed: [.monday: chest, .tuesday: legs])
        let next = plan.postpone(from: date(23), calendar: calendar)
        XCTAssertEqual(next, calendar.startOfDay(for: date(25)))
        XCTAssertNil(plan.session(on: date(23), today: date(23), calendar: calendar))
        XCTAssertEqual(plan.session(on: date(24), today: date(23), calendar: calendar), legs)
        XCTAssertEqual(plan.session(on: date(25), today: date(23), calendar: calendar), chest)
        XCTAssertEqual(plan.session(on: date(30), today: date(23), calendar: calendar), chest)
    }

    func testRotationCanDeferAndOnlyAdvancesOnceAfterCompletion() {
        let push = TrainingSession(name: "推")
        let pull = TrainingSession(name: "拉")
        var plan = Plan(mode: .rotation, rotation: [push, pull],
                        rotationDays: [.monday, .wednesday, .friday])
        XCTAssertEqual(plan.session(on: date(23), today: date(23), calendar: calendar), push)
        XCTAssertEqual(plan.postpone(from: date(23), calendar: calendar),
                       calendar.startOfDay(for: date(25)))
        XCTAssertNil(plan.session(on: date(23), today: date(23), calendar: calendar))
        XCTAssertEqual(plan.session(on: date(25), today: date(23), calendar: calendar), push)
        XCTAssertEqual(plan.session(on: date(25), today: date(25), calendar: calendar), push)
        plan.advance(on: date(25), calendar: calendar)
        plan.advance(on: date(25), calendar: calendar)
        XCTAssertNil(plan.session(on: date(25), today: date(25), calendar: calendar))
        XCTAssertEqual(plan.session(on: date(27), today: date(25), calendar: calendar), pull)
    }

    func testMissedTrainingDayDoesNotChangeRotationCursor() {
        let push = TrainingSession(name: "推")
        let pull = TrainingSession(name: "拉")
        let plan = Plan(mode: .rotation, rotation: [push, pull],
                        rotationDays: [.monday, .wednesday])
        XCTAssertEqual(plan.session(on: date(25), today: date(23), calendar: calendar), pull)
        XCTAssertEqual(plan.session(on: date(25), today: date(25), calendar: calendar), push)
    }

    func testHighCarbPreferenceAndSampleAllergenFiltering() {
        var athlete = Athlete()
        athlete.highCarbDays = [Weekday.on(.now)]
        athlete.exclusions = ["鸡蛋"]
        XCTAssertEqual(Menu.ranked(.breakfast, profile: athlete).first?.id, "bean")
        XCTAssertFalse(Menu.ranked(.breakfast, profile: athlete).contains { $0.id == "egg" })
        athlete.mealBudget = 10
        XCTAssertTrue(Menu.ranked(.breakfast, profile: athlete).isEmpty)
    }

    func testPlanWithDateOverridesRoundTrips() throws {
        var plan = Plan(fixed: [.monday: TrainingSession(name: "胸日")])
        XCTAssertNotNil(plan.postpone(from: date(23), calendar: calendar))
        let data = try JSONEncoder().encode(plan)
        XCTAssertEqual(try JSONDecoder().decode(Plan.self, from: data), plan)
    }

    func testGeneratedWeeksRespectAvailabilityAndRecoveryAcrossSunday() {
        let week = Weekday.allCases
        for mask in 1..<128 {
            let days = Set(week.indices.filter { mask & (1 << $0) != 0 }.map { week[$0] })
            for experience in Experience.allCases {
                var profile = Athlete()
                profile.experience = experience
                let result = Plan.suggested(profile: profile, days: days).fixed
                XCTAssertEqual(Set(result.keys), days)
                let strength = result.values.filter { $0.name != "轻松活动" }
                XCTAssertFalse(strength.isEmpty)
                XCTAssertLessThanOrEqual(strength.count, experience == .beginner ? 2 : 4)
                for i in week.indices {
                    guard let a = result[week[i]], let b = result[week[(i+1)%7]],
                          a.name != "轻松活动", b.name != "轻松活动" else { continue }
                    XCTAssertEqual(Set([a.name, b.name]), ["上肢训练", "下肢训练"])
                }
            }
        }
    }

    func testAdjacentDaysSplitAndAdditionalDaysHaveTimedActivity() throws {
        let profile = Athlete()
        let weekend = Plan.suggested(profile: profile, days: [.saturday, .sunday])
        XCTAssertEqual(weekend.fixed[.saturday]?.name, "上肢训练")
        XCTAssertEqual(weekend.fixed[.sunday]?.name, "下肢训练")
        let seven = Plan.suggested(profile: profile, days: Set(Weekday.allCases))
        let light = seven.fixed.values.filter { $0.name == "轻松活动" }
        XCTAssertEqual(light.count, 5)
        XCTAssertTrue(light.allSatisfy { $0.exercises.first?.timed == true })
        let walk = SetRecord(exercise: "轻松步行", reps: 15, kilograms: nil, timed: true)
        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(walk)) as? [String: Any])
        legacy.removeValue(forKey: "timed")
        legacy["reps"] = 8
        let old = try JSONDecoder().decode(SetRecord.self, from: JSONSerialization.data(withJSONObject: legacy))
        let log = WorkoutLog(date: .now, name: "组合", sets: [walk, old], withinPlan: false)
        XCTAssertEqual(log.repetitions, 8)
        XCTAssertEqual(log.activityMinutes, 15)
    }
}
