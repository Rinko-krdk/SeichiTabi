import Foundation

nonisolated struct AnitabiDetailPoint: Decodable, Sendable {
    let id: String
    let cn: String?
    let name: String
    let image: String?
    let geo: [Double]?
    let origin: String?
    let originURL: String?
    private enum CodingKeys: String, CodingKey { case id, cn, name, image, geo, origin, originURL }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        cn = try c.decodeIfPresent(String.self, forKey: .cn)
        name = try c.decode(String.self, forKey: .name)
        image = try c.decodeIfPresent(String.self, forKey: .image)
        geo = try? c.decode([Double].self, forKey: .geo)
        origin = try c.decodeIfPresent(String.self, forKey: .origin)
        originURL = try c.decodeIfPresent(String.self, forKey: .originURL)
    }
}

struct BangumiSearchPage: Decodable {
    let data: [BangumiSubject]
    let total: Int
    let limit: Int
    let offset: Int
}

struct BangumiSubject: Decodable, Identifiable {
    struct Images: Decodable { let common: String? }
    let id: Int
    let name: String
    let name_cn: String?
    let images: Images?

    var displayTitle: String {
        if let localizedName = name_cn?.trimmingCharacters(in: .whitespacesAndNewlines),
           !localizedName.isEmpty {
            return localizedName
        }
        return name
    }
}
