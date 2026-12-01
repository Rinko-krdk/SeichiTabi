//
//  AnitabiBangumiResponse.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/08/17.
//

import Foundation

struct AnitabiBangumiResponse: Decodable {
    let id: Int
    let cn: String?
    let title: String
    let city: String?
    let cover: String?
    var geo: [Double]
    var litePoints: [AnitabiLitePoint]
    var pointsLength: Int?

    init(id: Int, cn: String?, title: String, city: String?, cover: String?, geo: [Double], litePoints: [AnitabiLitePoint], pointsLength: Int? = nil) {
        self.id = id; self.cn = cn; self.title = title; self.city = city; self.cover = cover
        self.geo = geo; self.litePoints = litePoints; self.pointsLength = pointsLength
    }
    private enum CodingKeys: String, CodingKey { case id, cn, title, city, cover, geo, pointsLength }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        cn = try c.decodeIfPresent(String.self, forKey: .cn)
        title = try c.decode(String.self, forKey: .title)
        city = try c.decodeIfPresent(String.self, forKey: .city)
        cover = try c.decodeIfPresent(String.self, forKey: .cover)
        geo = (try? c.decode([Double].self, forKey: .geo)) ?? []
        pointsLength = try c.decodeIfPresent(Int.self, forKey: .pointsLength)
        litePoints = []
    }
}

struct AnitabiLitePoint: Decodable {
    let id: String
    let cn: String?
    let name: String
    let image: String?
    let ep: Int?
    let s: Int?
    let geo: [Double]
    var origin: String? = nil
    var originURL: String? = nil
}

struct AnitabiDetailPoint: Decodable {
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
