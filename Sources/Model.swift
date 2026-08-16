import Foundation

// MARK: - Unified menu model
//
// Every source is adapted into this shape, so the menu-bar rendering never
// branches on where the data came from.

struct Dish {
    let name: String
    let diets: [String]
    let portion: Int?
}

struct Section {
    let name: String       // "Lounas", "Aamupala", …
    let dishes: [Dish]
}

struct DayMenu {
    let stamp: Int         // yyyyMMdd
    let sections: [Section]
}

struct MenuData {
    let title: String
    let days: [DayMenu]
}

// MARK: - Source

enum Source: Codable, Equatable {
    /// Jamix public API, addressed the same way its web UI is: ?anro=&k=&mt=
    case jamix(customer: String, kitchen: String, menuType: Int?, title: String)
    /// Any wilma-foodmenu instance: base URL + provider endpoint.
    case wilma(base: String, path: String, title: String)

    var title: String {
        switch self {
        case let .jamix(_, _, _, t), let .wilma(_, _, t): return t
        }
    }

    var feedURL: URL? {
        switch self {
        case let .jamix(customer, kitchen, _, _):
            return URL(string: "https://fi.jamix.cloud/apps/menuservice/rest/haku/menu/\(customer)/\(kitchen)?lang=fi")
        case let .wilma(base, path, _):
            return URL(string: base.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + path)
        }
    }

    /// Where "open in browser" goes.
    var webURL: URL? {
        switch self {
        case let .jamix(customer, kitchen, menuType, _):
            var s = "https://fi.jamix.cloud/apps/menu/?anro=\(customer)&k=\(kitchen)"
            if let menuType { s += "&mt=\(menuType)" }
            return URL(string: s)
        case .wilma:
            return feedURL
        }
    }

    // Persistence. There is no built-in default — first launch opens the picker.

    private static let key = "source"

    static var current: Source? {
        get {
            guard let d = UserDefaults.standard.data(forKey: key) else { return nil }
            return try? JSONDecoder().decode(Source.self, from: d)
        }
        set {
            UserDefaults.standard.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: key)
        }
    }

    /// Parses https://fi.jamix.cloud/apps/menu/?anro=<customer>&k=<kitchen>&mt=<menuType>
    static func parse(jamixLink: String) -> Source? {
        guard let c = URLComponents(string: jamixLink.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        // The ids live in the query whether the link uses a fragment route or not.
        let pairs = (c.query ?? "") + "&" + (c.fragment ?? "")
        var q: [String: String] = [:]
        for part in pairs.split(whereSeparator: { $0 == "&" || $0 == "?" }) {
            let kv = part.split(separator: "=", maxSplits: 1)
            if kv.count == 2 { q[String(kv[0])] = String(kv[1]) }
        }
        guard let anro = q["anro"], let k = q["k"] else { return nil }
        return .jamix(customer: anro, kitchen: k, menuType: q["mt"].flatMap(Int.init),
                      title: "Jamix \(anro)/\(k)")
    }
}

// MARK: - Jamix payload

private struct JItem: Decodable { let name: String; let diets: String?; let portionSize: Int? }
private struct JOption: Decodable { let name: String; let menuItems: [JItem] }
private struct JDay: Decodable { let date: Int; let mealoptions: [JOption] }
private struct JMenu: Decodable { let days: [JDay]? }
private struct JType: Decodable { let menuTypeId: Int; let menus: [JMenu] }
private struct JKitchen: Decodable { let kitchenName: String; let menuTypes: [JType] }

// MARK: - wilma-foodmenu payload

private struct WNutrition: Decodable { let portionSize: Int?; let diets: [String]? }
private struct WMeal: Decodable { let name: String; let nutrition: WNutrition? }
private struct WMenu: Decodable { let name: String; let meals: [WMeal] }
private struct WDay: Decodable { let date: String; let menus: [WMenu] }
private struct WResponse: Decodable { let menu: [WDay] }

// MARK: - Fetching

enum Fetcher {
    static func load(_ source: Source, completion: @escaping (Result<MenuData, Error>) -> Void) {
        guard let url = source.feedURL else {
            return completion(.failure(Err("Kelvoton osoite")))
        }
        URLSession.shared.dataTask(with: url) { data, _, err in
            let result: Result<MenuData, Error>
            if let data {
                do { result = .success(try decode(data, for: source)) }
                catch { result = .failure(error) }
            } else {
                result = .failure(err ?? Err("Ei vastausta"))
            }
            DispatchQueue.main.async { completion(result) }
        }.resume()
    }

    private static func decode(_ data: Data, for source: Source) throws -> MenuData {
        switch source {
        case let .jamix(_, _, menuType, title):
            let kitchens = try JSONDecoder().decode([JKitchen].self, from: data)
            var byDay: [Int: [Section]] = [:]
            for k in kitchens {
                for t in k.menuTypes where menuType == nil || t.menuTypeId == menuType {
                    for m in t.menus {
                        for d in m.days ?? [] {
                            byDay[d.date, default: []] += d.mealoptions.map {
                                Section(name: $0.name, dishes: $0.menuItems.map(dish))
                            }
                        }
                    }
                }
            }
            return MenuData(title: kitchens.first?.kitchenName ?? title, days: sorted(byDay))

        case let .wilma(_, _, title):
            let r = try JSONDecoder().decode(WResponse.self, from: data)
            var byDay: [Int: [Section]] = [:]
            for d in r.menu {
                guard let stamp = stampFromISO(d.date) else { continue }
                byDay[stamp, default: []] += d.menus.map { m in
                    Section(name: m.name, dishes: m.meals.map {
                        Dish(name: $0.name,
                             diets: $0.nutrition?.diets ?? [],
                             portion: $0.nutrition?.portionSize)
                    })
                }
            }
            return MenuData(title: title, days: sorted(byDay))
        }
    }

    private static func dish(_ i: JItem) -> Dish {
        Dish(name: i.name,
             diets: (i.diets ?? "").split(separator: ",")
                 .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty },
             portion: i.portionSize)
    }

    private static func sorted(_ byDay: [Int: [Section]]) -> [DayMenu] {
        byDay.keys.sorted().map { DayMenu(stamp: $0, sections: byDay[$0]!) }
    }

}

/// "2026-08-17" or "2026-08-17T00:00:00" -> 20260817
func stampFromISO(_ s: String) -> Int? {
    let parts = s.prefix(10).split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3 else { return nil }
    return parts[0] * 10000 + parts[1] * 100 + parts[2]
}

struct Err: LocalizedError {
    let message: String
    init(_ m: String) { message = m }
    var errorDescription: String? { message }
}
