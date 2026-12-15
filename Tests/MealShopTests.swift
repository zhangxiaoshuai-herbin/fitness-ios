import XCTest
@testable import Fitness

final class MealShopTests: XCTestCase {
    func testShopShareTextPreservesDishAndRejectsAmbiguousLinks() {
        let url = "https://shop.example/order?dish=42&from=share#menu"
        for text in [url, "【哈尔滨门店】点这里：\(url)，进店点餐", "分享\n(\(url))", "\(url) \(url)"] {
            XCTAssertEqual(MealShop.link(inShareText: text)?.absoluteString, url)
        }
        for text in ["只有口令", "http://shop.example", "https://user@shop.example",
                     "\(url)\n另一家：https://other.example/order"] {
            XCTAssertNil(MealShop.link(inShareText: text))
        }
    }

    func testUnlinkedMealHasAUsableSearchKeywordWithoutPersonalData() throws {
        let chicken = try XCTUnwrap(Menu.options.first { $0.id == "chicken" })
        XCTAssertEqual(MealShops.deliveryKeyword(for: chicken), "鸡腿饭")
        XCTAssertEqual(chicken.protein.portionGrams, 120)
        XCTAssertEqual(chicken.protein.estimatedGrams, 30)
        XCTAssertEqual(chicken.protein.fdcID, 172388)
        XCTAssertEqual(Menu.options.count, 9)
        XCTAssertEqual(Meal.allCases.map { meal in Menu.options.filter { $0.meal == meal }.count }, [3, 3, 3])
        XCTAssertTrue(Menu.options.allSatisfy { !MealShops.deliveryKeyword(for: $0).isEmpty })
        XCTAssertEqual(MealShops.deliveryPage.scheme, "https")
        XCTAssertEqual(MealShops.deliveryPage.host, "i.waimai.meituan.com")
        XCTAssertNil(MealShops.deliveryPage.query)
    }
    @MainActor
    func testMealAfterWorkoutSkipsRecordedLunchAndKeepsItsOriginalSlot() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "state.json")
        let store = FitnessStore(stateURL: url)
        let noon = try XCTUnwrap(Calendar.current.date(bySettingHour: 12, minute: 30, second: 0, of: .now))
        XCTAssertEqual(store.remainingMeals(at: noon), [.lunch, .dinner])
        XCTAssertTrue(store.recordMeal(.lunch, date: noon, description: "牛肉面"))
        XCTAssertEqual(store.remainingMeals(at: noon), [.dinner])
        let draft = try XCTUnwrap(store.openWorkout(TrainingSession(name: "背部训练"), withinPlan: false))
        XCTAssertTrue(store.addSet(SetRecord(exercise: "划船", reps: 8, kilograms: 20), to: draft.id, exerciseIndex: 0))
        let finished = try XCTUnwrap(store.finishWorkout(draft.id, now: noon))
        XCTAssertNil(store.trainingBeforeMeal(.lunch, on: noon))
        XCTAssertTrue(store.recordMeal(.dinner, date: noon, description: "鸡腿饭"))
        let restored = FitnessStore(stateURL: url)
        XCTAssertTrue(restored.remainingMeals(at: noon).isEmpty)
        XCTAssertEqual(restored.trainingBeforeMeal(.dinner, on: noon)?.id, finished.id)
        let late = try XCTUnwrap(restored.openWorkout(TrainingSession(name: "拉伸"), withinPlan: false))
        XCTAssertTrue(restored.addSet(SetRecord(exercise: "拉伸", reps: 1, kilograms: nil), to: late.id, exerciseIndex: 0))
        XCTAssertEqual(restored.finishWorkout(late.id, now: noon)?.remainingMeals, [])
        XCTAssertEqual(restored.trainingBeforeMeal(.dinner, on: noon)?.id, finished.id)
        let nextDay = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 1, to: noon))
        XCTAssertEqual(restored.remainingMeals(at: Calendar.current.startOfDay(for: nextDay)), Meal.allCases)
        XCTAssertNil(restored.trainingBeforeMeal(.dinner, on: nextDay))
    }

    @MainActor
    func testEatenMealsAreExplicitAndSurviveChangedRecommendationsAndRelaunch() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "state.json")
        let store = FitnessStore(stateURL: url)
        let day = Calendar.current.startOfDay(for: .now)
        let yesterday = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: -1, to: day))
        let tomorrow = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 1, to: day))
        store.switchMeal(.lunch, date: day)
        XCTAssertNil(store.eatenMeal(.lunch, date: day))
        XCTAssertTrue(store.recordMeal(.lunch, date: day, description: " 牛肉面 "))
        XCTAssertTrue(store.recordMeal(.lunch, date: yesterday, description: "番茄炒蛋"))
        store.switchMeal(.lunch, date: day)
        store.chooseMealCity(.beijing)
        let reopened = FitnessStore(stateURL: url)
        XCTAssertEqual(reopened.eatenMeal(.lunch, date: day), "牛肉面")
        XCTAssertNil(reopened.eatenMeal(.dinner, date: day))
        XCTAssertFalse(reopened.recordMeal(.lunch, date: tomorrow, description: "面"))
        XCTAssertFalse(reopened.recordMeal(.lunch, date: day, description: " "))
        XCTAssertTrue(reopened.recordMeal(.lunch, date: day, description: "牛肉面、青菜"))
        XCTAssertTrue(reopened.recordMeal(.lunch, date: day, description: nil))
        XCTAssertNil(reopened.eatenMeal(.lunch, date: day))
        XCTAssertEqual(reopened.eatenMeal(.lunch, date: yesterday), "番茄炒蛋")
    }

    @MainActor
    func testMealAfterFinishRespectsDatePreferenceAndCity() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = FitnessStore(stateURL: folder.appending(path: "state.json"))
        let noon = try XCTUnwrap(Calendar.current.date(bySettingHour: 12, minute: 30, second: 0, of: .now))
        store.chooseMealCity(.beijing)
        let draft = try XCTUnwrap(store.openWorkout(TrainingSession(name: "背部训练"), withinPlan: false))
        XCTAssertTrue(store.addSet(SetRecord(exercise: "划船", reps: 8, kilograms: 20), to: draft.id, exerciseIndex: 0))
        XCTAssertNil(store.trainingBeforeMeal(.lunch, on: noon))
        XCTAssertEqual(store.selectedMeal(.lunch, date: noon)?.id, "tofu")
        XCTAssertNotNil(store.finishWorkout(draft.id, now: noon))
        XCTAssertEqual(store.selectedMeal(.lunch, date: noon)?.id, "beef")
        XCTAssertTrue(store.setMealShop(MealShop(name: "测试门店", url: "https://example.com/menu"), food: "chicken", city: .beijing))
        XCTAssertEqual(store.selectedMeal(.lunch, date: noon)?.id, "chicken")
        XCTAssertNil(store.trainingBeforeMeal(.breakfast, on: noon))
        XCTAssertNil(store.trainingBeforeMeal(.lunch, on: noon.addingTimeInterval(86400)))
        store.switchMeal(.lunch, date: noon)
        XCTAssertEqual(store.selectedMeal(.lunch, date: noon)?.id, "beef")
        var profile = store.profile
        profile.exclusions = ["大豆"]
        XCTAssertTrue(store.updateDiet(profile))
        XCTAssertFalse(store.mealChoices(.lunch, date: noon).contains { $0.id == "tofu" })
        profile.mealBudget = 28
        XCTAssertTrue(store.updateDiet(profile))
        XCTAssertEqual(store.selectedMeal(.lunch, date: noon)?.id, "chicken")
        profile.mealBudget = 10
        XCTAssertTrue(store.updateDiet(profile))
        XCTAssertNil(store.selectedMeal(.lunch, date: noon))
    }
    @MainActor
    func testCityAndDishAreIndependentAndPersistOnRelaunch() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "meals.json")
        let store = FitnessStore(stateURL: url)
        let shop = MealShop(name: "测试分店", url: "https://example.org/menu")
        XCTAssertNil(store.data.mealCity)
        store.chooseMealCity(.harbin)
        XCTAssertTrue(store.setMealShop(shop, food: "chicken", city: .harbin))
        let restored = FitnessStore(stateURL: url)
        XCTAssertEqual(restored.data.mealCity, .harbin)
        XCTAssertEqual(MealShops.match(food: "chicken", city: .harbin, personal: restored.data.mealShops, partners: [:])?.shop, shop)
        XCTAssertNil(MealShops.match(food: "chicken", city: .beijing, personal: restored.data.mealShops, partners: [:]))
        XCTAssertNil(MealShops.match(food: "fish", city: .harbin, personal: restored.data.mealShops, partners: [:]))
        XCTAssertTrue(restored.setMealShop(nil, food: "chicken", city: .harbin))
        XCTAssertNil(restored.data.mealShops?["哈尔滨"]?["chicken"])
    }

    func testOnlyUsableLinksOverrideTheCityCatalog() {
        let listing = MealShop(name: "测试门店", url: "https://example.com/food")
        let catalog = ["北京": ["egg": listing]]
        for bad in ["http://example.org", "https://user@example.org", "file:///order", "menu"] {
            let personal = ["北京": ["egg": MealShop(name: "测试", url: bad)]]
            let result = MealShops.match(food: "egg", city: .beijing, personal: personal, partners: catalog)
            XCTAssertEqual(result?.shop, listing)
            XCTAssertEqual(result?.personal, false)
        }
        XCTAssertEqual(MealShops.match(food: "egg", city: .beijing, personal: catalog, partners: catalog)?.personal, true)
    }
}
