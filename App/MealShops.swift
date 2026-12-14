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
