import Foundation

struct AnitabiSpotSource {
    let key: AnitabiSourceKey
    let workTitle: String
    let imageURL: URL?
    let origin: String?
    let originURL: URL?
}

struct AnitabiSpotCandidate: Identifiable {
    let name: String
    let coordinate: SpotCoordinate?
    let source: AnitabiSpotSource

    var id: AnitabiSourceKey { source.key }

    var mapURL: URL? {
        if let url = source.originURL,
           let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           ["anitabi.cn", "www.anitabi.cn"].contains(components.host?.lowercased() ?? ""),
           components.path == "/map", components.port == nil,
           components.queryItems?.filter({ $0.name == "bangumiId" }).map(\.value) == [String(id.bangumiID)],
           components.queryItems?.filter({ $0.name == "pid" }).map(\.value) == [id.pointID] {
            return url
        }
        return Self.workMapURL(for: id.bangumiID)
    }

    static func workMapURL(for id: Int) -> URL? {
        guard id > 0 else { return nil }
        return URL(string: "https://anitabi.cn/map?bangumiId=\(id)")
    }

    init?(point: AnitabiDetailPoint, work: BangumiSubject) {
        guard let key = AnitabiSourceKey(bangumiID: work.id, pointID: point.id),
              let name = Self.nonblank(point.cn) ?? Self.nonblank(point.name) else { return nil }
        self.name = name
        if let geo = point.geo, geo.count >= 2 {
            let coordinate = SpotCoordinate(latitude: geo[0], longitude: geo[1])
            self.coordinate = coordinate.isValid ? coordinate : nil
        } else {
            coordinate = nil
        }
        let origin = Self.nonblank(point.origin)
        let originURL = Self.httpsURL(point.originURL)
        source = AnitabiSpotSource(key: key, workTitle: work.displayTitle,
            imageURL: origin != nil && originURL != nil ? Self.httpsURL(point.image) : nil,
            origin: origin, originURL: originURL)
    }

    private static func nonblank(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else { return nil }
        return trimmed
    }

    private static func httpsURL(_ value: String?) -> URL? {
        guard let value = nonblank(value), let url = URL(string: value),
              url.scheme?.lowercased() == "https", url.host != nil,
              url.user == nil, url.password == nil else { return nil }
        return url
    }
}
