import XCTest
@testable import Fitness

final class WeeklyPlannerTests: XCTestCase {
    func testFrequencyPresetsAndExactFullBodyEligibility() {
        let week = Weekday.allCases
        for n in 1...7 { XCTAssertEqual(WeekSplit.preset(n).count, n) }
        for mask in 1..<128 {
            let selected = Set(week.indices.filter { mask & (1 << $0) != 0 }.map { week[$0] })
            let plan = Plan.suggested(profile: Athlete(), days: selected, split: .fullBody)
            XCTAssertEqual(Set(plan.fixed.keys), selected)
            let strength = plan.fixed.filter { $0.value.name == "全身训练" }.keys
            if plan.suggestedSplit == .fullBody {
                XCTAssertEqual(strength.count, 3)
                for i in week.indices where strength.contains(week[i]) {
                    XCTAssertFalse(strength.contains(week[(i + 1) % 7]))
                }
            } else {
                XCTAssertLessThanOrEqual(strength.count, 2)
            }
        }
        let bad: Set<Weekday> = [.sunday, .monday, .thursday]
        XCTAssertEqual(WeekSplit.validated(.fullBody, for: Athlete(), days: bad), .balanced)
    }

    func testFiveAndSixDaySplitUsesRequestedDaysAndRequiresEquipmentAndExperience() throws {
        var athlete = Athlete()
        let week = Weekday.allCases
        let seven = Set(week)
        XCTAssertEqual(WeekSplit.validated(.pushPullLegs, for: athlete, days: seven), .balanced)
        athlete.experience = .regular
        XCTAssertEqual(WeekSplit.validated(.pushPullLegs, for: athlete, days: seven), .balanced)
        athlete.equipment = .gym
        XCTAssertEqual(WeekSplit.validated(.pushPullLegs, for: athlete, days: WeekSplit.preset(4)), .balanced)
        let targets: [String: Set<String>] = ["上肢训练": ["推","拉"], "下肢训练":["腿"],
                                            "推训练":["推"], "拉训练":["拉"], "腿部训练":["腿"]]
        for mask in 1..<128 where mask.nonzeroBitCount >= 5 {
            let selected = Set(week.indices.filter { mask & (1 << $0) != 0 }.map { week[$0] })
            let plan = Plan.suggested(profile: athlete, days: selected, split: .pushPullLegs)
            XCTAssertEqual(Set(plan.fixed.keys), selected)
            let trained = week.map { targets[plan.fixed[$0]?.name ?? ""] ?? Set<String>() }
            XCTAssertEqual(trained.filter { !$0.isEmpty }.count, min(6, selected.count))
            for part in ["推","拉","腿"] { XCTAssertEqual(trained.filter { $0.contains(part) }.count, 2) }
            for i in week.indices { XCTAssertTrue(trained[i].isDisjoint(with: trained[(i+1)%7])) }
            XCTAssertEqual(try JSONDecoder().decode(Plan.self, from: JSONEncoder().encode(plan)), plan)
        }
    }

    func testPlanExercisesExistAndUseOnlyAvailableGearAndCorrectUnits() throws {
        let library = Dictionary(uniqueKeysWithValues: LibraryMovement.all.map { ($0.name, $0) })
        for equipment in Equipment.allCases {
            for experience in Experience.allCases {
                for minutes in [15, 30, 45] {
                    for split in WeekSplit.allCases {
                        var profile = Athlete()
                        profile.experience = experience
                        profile.equipment = equipment
                        profile.minutes = minutes
                        profile.goal = .fatLoss
                        for n in [2, 3, 4, 5, 6, 7] {
                            let plan = Plan.suggested(profile: profile, days: WeekSplit.preset(n), split: split)
                            for session in plan.fixed.values {
                                XCTAssertFalse(session.exercises.isEmpty)
                                let names = session.exercises.map(\.name)
                                XCTAssertEqual(Set(names).count, names.count)
                                if minutes <= 20 { XCTAssertLessThanOrEqual(names.count, 3) }
                                for item in session.exercises {
                                    let movement = try XCTUnwrap(library[item.name], item.name)
                                    XCTAssertEqual(movement.unit, item.unit)
                                    if equipment == .bodyweight { XCTAssertEqual(movement.gear, "徒手", item.name) }
                                    if equipment == .dumbbell { XCTAssertTrue(["徒手", "哑铃"].contains(movement.gear), item.name) }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    func testBalancedPlanVariesFullBodyDaysAndKeepsOldPlansReadable() throws {
        let plan = Plan.suggested(profile: Athlete(), days: [.monday, .wednesday, .friday])
        let first = try XCTUnwrap(plan.fixed[.monday])
        let second = try XCTUnwrap(plan.fixed[.friday])
        XCTAssertNotEqual(first.exercises.map(\.name), second.exercises.map(\.name))
        XCTAssertEqual(plan.loadSummary, "力量 2 天 · 轻松活动 1 天 · 休息 4 天")
        var saved = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(plan)) as? [String: Any])
        saved.removeValue(forKey: "suggestedSplit")
        let old = try JSONDecoder().decode(Plan.self, from: JSONSerialization.data(withJSONObject: saved))
        XCTAssertNil(old.suggestedSplit)
        XCTAssertEqual(old.fixed, plan.fixed)
    }
}
