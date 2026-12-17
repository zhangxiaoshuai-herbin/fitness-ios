import Foundation

enum MealCity: String, CaseIterable, Codable {
    case harbin = "哈尔滨"
    case beijing = "北京"
}

struct MealShop: Codable, Equatable {
    let name: String
    let url: String

    var destination: URL? {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return Self.httpsURL(url)
    }

    private static func httpsURL(_ value: String) -> URL? {
        guard let parts = URLComponents(string: value), parts.scheme?.lowercased() == "https",
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil
        else { return nil }
        return parts.url
    }

    private static let shareLinks = try! NSRegularExpression(
        pattern: #"https?://[^\s<>"“”「」『』【】，。！？；、（）]+"#, options: .caseInsensitive)

    static func link(inShareText text: String) -> URL? {
        let fullRange = NSRange(text.startIndex..<text.endIndex, in: text)
        let candidates = shareLinks.matches(in: text, range: fullRange).compactMap { match -> String? in
            guard let range = Range(match.range, in: text) else { return nil }
            var value = String(text[range])
            if range.lowerBound > text.startIndex,
               text[text.index(before: range.lowerBound)] == "(", value.hasSuffix(")") { value.removeLast() }
            return value
        }
        let unique = Set(candidates)
        guard unique.count == 1, let value = unique.first else { return nil }
        return httpsURL(value)
    }
}

typealias MealShopDirectory = [String: [String: MealShop]]

enum MealShops {
    static let deliveryPage = URL(string: "https://i.waimai.meituan.com/")!

    struct Saved: Identifiable {
        let id: String
        let item: MealOption?
        let shop: MealShop
        let reason: String?

        var destination: URL? { reason == nil ? shop.destination : nil }

        fileprivate init(id: String, shop: MealShop, profile: Athlete) {
            self.id = id
            self.shop = shop
            item = Menu.options.first { $0.id == id }
            var restrictions = [String]()
            if let item {
                let avoided = item.allergens.intersection(profile.exclusions).sorted()
                if !avoided.isEmpty {
                    restrictions.append("含" + avoided.joined(separator: "、") + "，已按忌口隐藏点餐入口")
                }
                if item.price > profile.mealBudget {
                    restrictions.append("示例 ¥\(item.price)，超过预算 ¥\(profile.mealBudget)")
                }
            } else {
                restrictions.append("这道菜已从菜单移除")
            }
            if shop.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                restrictions.append("缺少店铺名称")
            } else if shop.destination == nil {
                restrictions.append("店铺链接无效")
            }
            reason = restrictions.isEmpty ? nil : restrictions.joined(separator: " · ")
        }

        fileprivate var order: (Int, String, String, String) {
            let slot = item.flatMap { Meal.allCases.firstIndex(of: $0.meal) } ?? Meal.allCases.count
            return (slot, item?.name ?? "", shop.name, id)
        }
    }

    // Read saved links independently of today's recommendations, diary and partner
    // listing. Even a retired dish or invalid link must remain removable.
    static func saved(in city: MealCity, directory: MealShopDirectory?, profile: Athlete) -> [Saved] {
        guard let entries = directory?[city.rawValue] else { return [] }
        return entries.map { Saved(id: $0.key, shop: $0.value, profile: profile) }
            .sorted { $0.order < $1.order }
    }

    static func deliveryKeyword(for option: MealOption) -> String {
        option.deliveryKeyword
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
