import XCTest
@testable import Fitness

final class MealPlanningTests: XCTestCase {
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private var url: URL { folder.appending(path: "meals.json") }
    private let today = Calendar.current.startOfDay(for: .now)

    private func daysAgo(_ count: Int) throws -> Date {
        try XCTUnwrap(Calendar.current.date(byAdding: .day, value: -count, to: today))
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
        super.tearDown()
    }

    @MainActor
    func testOnlyExactMealsInThePreviousThreeCalendarDaysMoveBack() throws {
        let store = FitnessStore(stateURL: url)
        let original = store.mealChoices(.lunch, date: today).map(\.id)
        let yesterday = try daysAgo(1)
        XCTAssertTrue(store.recordMeal(.dinner, date: yesterday, description: "香菇豆腐饭"))
        XCTAssertTrue(store.recordMeal(.lunch, date: try daysAgo(4), description: "香菇豆腐饭"))
        XCTAssertTrue(store.recordMeal(.lunch, date: yesterday, description: "香菇豆腐饭加青菜"))
        XCTAssertEqual(store.mealChoices(.lunch, date: today).map(\.id), original)

        XCTAssertTrue(store.recordMeal(.lunch, date: try daysAgo(3), description: "白菜炖豆腐配花卷"))
        XCTAssertTrue(store.recordMeal(.lunch, date: try daysAgo(2), description: "鸡腿杂粮饭"))
        XCTAssertTrue(store.recordMeal(.lunch, date: yesterday, description: "  香菇豆腐饭\n"))
        let updated = store.mealChoices(.lunch, date: today).map(\.id)
        XCTAssertEqual(Array(updated.suffix(3)), ["cabbageTofu", "chicken", "tofu"])
        XCTAssertEqual(FitnessStore(stateURL: url).mealChoices(.lunch, date: today).map(\.id), updated)
    }

    @MainActor
    func testRecentMealsComeAfterShopAndCarbPreferencesButBeforeWorkoutProtein() throws {
        let store = FitnessStore(stateURL: url)
        let noon = try XCTUnwrap(Calendar.current.date(bySettingHour: 12, minute: 30, second: 0, of: today))
        let draft = try XCTUnwrap(store.openWorkout(TrainingSession(name: "背部训练"), withinPlan: false))
        XCTAssertTrue(store.addSet(SetRecord(exercise: "划船", reps: 8, kilograms: 20), to: draft.id, exerciseIndex: 0))
        XCTAssertNotNil(store.finishWorkout(draft.id, now: noon))
        XCTAssertEqual(store.mealChoices(.lunch, date: noon).first?.id, "beef")
        XCTAssertTrue(store.recordMeal(.lunch, date: try daysAgo(1), description: "牛肉杂粮饭"))
        XCTAssertEqual(store.mealChoices(.lunch, date: noon).last?.id, "beef")

        var profile = store.profile
        profile.highCarbDays = [Weekday.on(noon)]
        XCTAssertTrue(store.updateDiet(profile))
        let ranked = store.mealChoices(.lunch, date: noon)
        XCTAssertEqual(ranked.prefix(while: { $0.higherCarbOption }).last?.id, "beef")
        store.chooseMealCity(.beijing)
        let shop = MealShop(name: "测试门店", url: "https://example.com/menu")
        XCTAssertTrue(store.setMealShop(shop, food: "beef", city: .beijing))
        XCTAssertEqual(store.mealChoices(.lunch, date: noon).first?.id, "beef")
    }

    @MainActor
    func testExplicitChoiceSurvivesRecentMealsAndRejectsStaleEdits() throws {
        let store = FitnessStore(stateURL: url)
        let yesterday = try daysAgo(1)
        XCTAssertFalse(store.chooseMeal("chicken", for: .lunch, date: yesterday))
        XCTAssertFalse(store.chooseMeal("egg", for: .lunch, date: today))
        XCTAssertTrue(store.chooseMeal("chicken", for: .lunch, date: today))
        XCTAssertTrue(store.recordMeal(.lunch, date: yesterday, description: "鸡腿杂粮饭"))
        let restored = FitnessStore(stateURL: url)
        XCTAssertEqual(restored.mealChoices(.lunch, date: today).last?.id, "chicken")
        XCTAssertEqual(restored.selectedMeal(.lunch, date: today)?.id, "chicken")
        var profile = restored.profile
        profile.exclusions = ["大豆"]
        XCTAssertTrue(restored.updateDiet(profile))
        XCTAssertFalse(restored.chooseMeal("tofu", for: .lunch, date: today))
        XCTAssertTrue(restored.recordMeal(.lunch, date: today, description: "牛肉面"))
        let previous = restored.data.mealSelections
        XCTAssertFalse(restored.chooseMeal("beef", for: .lunch, date: today))
        XCTAssertEqual(restored.data.mealSelections, previous)
        XCTAssertEqual(restored.eatenMeal(.lunch, date: today), "牛肉面")
    }

    @MainActor
    func testMealDisplayKeepsDiarySeparateFromCurrentSuggestions() throws {
        let store = FitnessStore(stateURL: url)
        let yesterday = try daysAgo(1)
        guard case .unrecorded = store.mealDisplay(.lunch, on: yesterday) else {
            return XCTFail("过去未记录的餐次不能显示今日推荐")
        }
        XCTAssertTrue(store.recordMeal(.lunch, date: yesterday, description: "牛肉面"))
        guard case .suggestion(let food) = store.mealDisplay(.lunch, on: today) else {
            return XCTFail("昨天的实吃记录不能替代今天的推荐")
        }
        XCTAssertEqual(food?.id, "tofu")
        var profile = store.profile
        profile.mealBudget = 10
        XCTAssertTrue(store.updateDiet(profile))
        guard case .suggestion(nil) = store.mealDisplay(.lunch, on: today) else {
            return XCTFail("没有符合预算的菜时应保留当日空推荐")
        }
        XCTAssertTrue(store.recordMeal(.lunch, date: today, description: "馄饨"))
        for (day, expected) in [(yesterday, "牛肉面"), (today, "馄饨")] {
            guard case .recorded(let text) = store.mealDisplay(.lunch, on: day) else {
                return XCTFail("实际记录不能被预算过滤掉")
            }
            XCTAssertEqual(text, expected)
        }
    }
}
