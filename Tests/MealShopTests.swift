import XCTest
@testable import Fitness

final class MealShopTests: XCTestCase {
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
