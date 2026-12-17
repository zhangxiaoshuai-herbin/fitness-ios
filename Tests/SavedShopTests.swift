import XCTest
@testable import Fitness

final class SavedShopTests: XCTestCase {
    private let local = MealShop(name: "常点一店", url: "https://shop.example/one?dish=3#menu")
    private let other = MealShop(name: "常点二店", url: "https://shop.example/two")
    private let broken = MealShop(name: "旧门店", url: "http://shop.example/old")

    private func temporaryState() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return root.appending(path: "state.json")
    }

    func testPersonalDirectoryIncludesUnavailableItemsAndKeepsAMealThenNameOrder() throws {
        let directory: MealShopDirectory = [
            "哈尔滨": ["retiredB": other, "fish": local, "chicken": other, "egg": local,
                    "retiredA": other, "beef": broken, "bean": local],
            "北京": ["egg": other]
        ]
        let profile = Athlete()
        let entries = MealShops.saved(in: .harbin, directory: directory, profile: profile)
        XCTAssertEqual(entries.map(\.id), ["bean", "egg", "beef", "chicken", "fish", "retiredA", "retiredB"])
        let invalid = try XCTUnwrap(entries.first { $0.id == "beef" })
        XCTAssertEqual(invalid.shop, broken)
        XCTAssertNotNil(invalid.item)
        XCTAssertTrue(invalid.reason?.contains("链接无效") == true)
        XCTAssertNil(invalid.destination)
        let retired = try XCTUnwrap(entries.last)
        XCTAssertNil(retired.item)
        XCTAssertTrue(retired.reason?.contains("移除") == true)
        XCTAssertNil(retired.destination)
        let beijing = MealShops.saved(in: .beijing, directory: directory, profile: profile)
        XCTAssertEqual(beijing.map(\.id), ["egg"])
        XCTAssertEqual(beijing.first?.destination?.absoluteString, other.url)
        XCTAssertTrue(MealShops.saved(in: .beijing, directory: nil, profile: profile).isEmpty)
    }

    func testUsableSavedLinksFollowTheSameBudgetAndExclusionsAsMealSuggestions() {
        let allergens = ["鸡蛋", "乳制品", "大豆", "鱼"]
        let all = Dictionary(uniqueKeysWithValues: Menu.options.map { ($0.id, local) })
        XCTAssertEqual(all.count, 21)
        var profile = Athlete()
        for budget in stride(from: 10, through: 150, by: 5) {
            profile.mealBudget = budget
            for mask in 0..<(1 << allergens.count) {
                profile.exclusions = Set(allergens.indices.compactMap { mask & (1 << $0) != 0 ? allergens[$0] : nil })
                let expected = Set(Meal.allCases.flatMap { Menu.ranked($0, profile: profile) }.map(\.id))
                let links = MealShops.saved(in: .harbin, directory: ["哈尔滨": all], profile: profile)
                XCTAssertEqual(links.count, all.count)
                XCTAssertEqual(Set(links.filter { $0.destination != nil }.map(\.id)), expected,
                               "Budget \(budget) excludes \(profile.exclusions)")
            }
        }
    }

    func testBudgetAndExclusionsBlockOpeningButNeverHideSavedLinks() throws {
        let directory = ["哈尔滨": ["egg": local, "beef": other, "bean": local]]
        var profile = Athlete()
        profile.exclusions = ["鸡蛋", "大豆"]
        profile.mealBudget = 15
        let entries = MealShops.saved(in: .harbin, directory: directory, profile: profile)
        XCTAssertEqual(entries.count, 3)
        XCTAssertTrue(entries.allSatisfy { $0.destination == nil })
        let egg = try XCTUnwrap(entries.first { $0.id == "egg" }?.reason)
        for text in ["鸡蛋", "大豆", "¥16", "¥15"] { XCTAssertTrue(egg.contains(text)) }
        XCTAssertFalse(try XCTUnwrap(entries.first { $0.id == "bean" }?.reason).contains("预算"))
        XCTAssertTrue(try XCTUnwrap(entries.first { $0.id == "beef" }?.reason).contains("预算"))
        profile.exclusions = []
        profile.mealBudget = 16
        let eligible = MealShops.saved(in: .harbin, directory: directory, profile: profile)
        XCTAssertEqual(eligible.filter { $0.reason == nil }.map(\.id), ["bean", "egg"])
        XCTAssertEqual(eligible.first { $0.id == "egg" }?.destination?.absoluteString, local.url)
    }

    @MainActor
    func testChangingCitiesNeverRetargetsAnEditorOrOverwritesANewerLink() async throws {
        let file = try temporaryState()
        let store = FitnessStore(stateURL: file)
        store.chooseMealCity(.harbin)
        XCTAssertTrue(store.replaceMealShop(local, food: "chicken", city: .harbin, replacing: nil))
        store.chooseMealCity(.beijing)
        XCTAssertTrue(store.replaceMealShop(other, food: "chicken", city: .beijing, replacing: nil))
        let renamed = MealShop(name: "换过店名", url: local.url)
        XCTAssertTrue(store.replaceMealShop(renamed, food: "chicken", city: .harbin, replacing: local))
        XCTAssertFalse(store.replaceMealShop(other, food: "chicken", city: .harbin, replacing: nil))
        XCTAssertFalse(store.replaceMealShop(nil, food: "chicken", city: .harbin, replacing: local))
        XCTAssertFalse(store.replaceMealShop(local, food: "chicken", city: .harbin, replacing: other))
        let changedURL = MealShop(name: renamed.name, url: other.url)
        XCTAssertTrue(store.replaceMealShop(changedURL, food: "chicken", city: .harbin, replacing: renamed))
        XCTAssertFalse(store.replaceMealShop(nil, food: "chicken", city: .harbin, replacing: renamed))
        XCTAssertFalse(store.replaceMealShop(broken, food: "chicken", city: .harbin, replacing: changedURL))
        let reopened = FitnessStore(stateURL: file)
        XCTAssertEqual(reopened.data.mealCity, .beijing)
        XCTAssertEqual(reopened.data.mealShops, ["哈尔滨": ["chicken": changedURL], "北京": ["chicken": other]])
        XCTAssertTrue(reopened.replaceMealShop(nil, food: "chicken", city: .harbin, replacing: changedURL))
        XCTAssertFalse(reopened.replaceMealShop(local, food: "chicken", city: .harbin, replacing: changedURL))
        XCTAssertEqual(FitnessStore(stateURL: file).data.mealShops, ["北京": ["chicken": other]])
    }

    @MainActor
    func testFullDiaryAndChangedPreferencesDoNotPreventDeletingLegacyEntries() async throws {
        let file = try temporaryState()
        var state = AppData()
        state.mealShops = ["哈尔滨": ["tofu": local, "unknown": other, "chicken": broken]]
        try JSONEncoder().encode(state).write(to: file)
        let store = FitnessStore(stateURL: file)
        for meal in Meal.allCases { XCTAssertTrue(store.recordMeal(meal, date: .now, description: "家常菜")) }
        let diary = store.data.mealDiary
        var profile = store.profile
        profile.exclusions = ["大豆"]
        profile.mealBudget = 10
        XCTAssertTrue(store.updateDiet(profile))
        XCTAssertTrue(store.remainingMeals(at: .now).isEmpty)
        XCTAssertTrue(store.mealChoices(.lunch, date: .now).isEmpty)
        let entries = MealShops.saved(in: .harbin, directory: store.data.mealShops, profile: store.profile)
        XCTAssertEqual(entries.count, 3)
        XCTAssertTrue(entries.allSatisfy { $0.destination == nil })
        XCTAssertFalse(store.replaceMealShop(local, food: "unknown", city: .harbin, replacing: other))
        for entry in entries {
            XCTAssertTrue(store.replaceMealShop(nil, food: entry.id, city: .harbin, replacing: entry.shop))
        }
        let reopened = FitnessStore(stateURL: file)
        XCTAssertNil(reopened.data.mealShops)
        XCTAssertEqual(reopened.data.mealDiary, diary)
        XCTAssertEqual(reopened.profile, profile)
    }

    @MainActor
    func testWriteFailureKeepsOriginalUntilSuccessfulRetry() async throws {
        let file = try temporaryState()
        let store = FitnessStore(stateURL: file)
        XCTAssertTrue(store.setMealShop(local, food: "egg", city: .harbin))
        let backup = file.deletingLastPathComponent().appending(path: "backup.json")
        let files = FileManager.default
        try files.moveItem(at: file, to: backup)
        try files.createDirectory(at: file, withIntermediateDirectories: false)
        XCTAssertFalse(store.replaceMealShop(other, food: "egg", city: .harbin, replacing: local))
        XCTAssertFalse(store.replaceMealShop(nil, food: "egg", city: .harbin, replacing: local))
        XCTAssertNotNil(store.storageError)
        XCTAssertEqual(store.data.mealShops?["哈尔滨"]?["egg"], local)
        try files.removeItem(at: file)
        try files.moveItem(at: backup, to: file)
        XCTAssertEqual(FitnessStore(stateURL: file).data.mealShops?["哈尔滨"]?["egg"], local)
        XCTAssertTrue(store.replaceMealShop(other, food: "egg", city: .harbin, replacing: local))
        XCTAssertNil(store.storageError)
        XCTAssertEqual(FitnessStore(stateURL: file).data.mealShops?["哈尔滨"]?["egg"], other)
    }
}
