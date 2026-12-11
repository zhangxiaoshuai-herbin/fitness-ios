import Foundation

enum MealCity: String, CaseIterable, Codable {
    case harbin = "哈尔滨"
    case beijing = "北京"
}

struct MealShop: Codable, Equatable {
    let name: String
    let url: String

    var destination: URL? {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let parts = URLComponents(string: url), parts.scheme?.lowercased() == "https",
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil
        else { return nil }
        return parts.url
    }
}

typealias MealShopDirectory = [String: [String: MealShop]]

enum MealShops {
    static let deliveryPage = URL(string: "https://i.waimai.meituan.com/")!

    static func deliveryKeyword(for option: MealOption) -> String {
        switch option.id {
        case "yogurt": "酸奶燕麦"
        case "egg": "鸡蛋玉米"
        case "bean": "无糖豆浆 燕麦"
        case "chicken": "鸡腿饭"
        case "beef": "牛肉杂粮饭"
        case "tofu": "香菇豆腐饭"
        case "fish": "清蒸鱼饭"
        case "turkey": "鸡肉红薯饭"
        case "lentil": "扁豆蔬菜饭"
        default: option.name
        }
    }

    static let partners: MealShopDirectory = {
        guard let url = Bundle.main.url(forResource: "MealPartners", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let directory = try? JSONDecoder().decode(MealShopDirectory.self, from: data)
        else { return [:] }
        return directory
    }()

    static func match(food: String, city: MealCity, personal: MealShopDirectory?,
                      partners: MealShopDirectory = MealShops.partners) -> (shop: MealShop, personal: Bool)? {
        if let saved = personal?[city.rawValue]?[food], saved.destination != nil { return (saved, true) }
        if let listed = partners[city.rawValue]?[food], listed.destination != nil { return (listed, false) }
        return nil
    }
}
