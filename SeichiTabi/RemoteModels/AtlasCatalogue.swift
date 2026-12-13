import Foundation

nonisolated struct AtlasPoint: Identifiable, Sendable {
    let id: AnitabiSourceKey
    let coordinate: SpotCoordinate
    let priority: Int
}

nonisolated struct AtlasWork: Identifiable, Sendable {
    let id: Int
    let title: String
    let localizedTitle: String?
    let points: [AtlasPoint]
}

nonisolated struct AtlasSeries: Identifiable, Sendable {
    let id: String
    let title: String
    let workIDs: Set<Int>

    // Curated Bangumi IDs that also exist in the local Anitabi sample.
    static let all: [Self] = [
        .init(id: "hanasaku-iroha", title: "花咲くいろは", workIDs: [22759]),
        .init(id: "love-live-sunshine", title: "ラブライブ！サンシャイン!!", workIDs: [165553, 210272]),
        .init(id: "yuru-yuri", title: "ゆるゆり", workIDs: [14588, 28900, 99796])
    ]

    static func containing(workID: Int) -> Self? {
        all.first { $0.workIDs.contains(workID) }
    }
}

nonisolated struct AtlasIndex: Sendable {
    let revision: String
    let modified: Double
    let works: [AtlasWork]
    let worksByID: [Int: AtlasWork]
    let pointCount: Int

    init(revision: String, modified: Double, works: [AtlasWork]) {
        self.revision = revision
        self.modified = modified
        self.works = works
        worksByID = Dictionary(uniqueKeysWithValues: works.map { ($0.id, $0) })
        pointCount = works.reduce(0) { $0 + $1.points.count }
    }
}

nonisolated struct AtlasSpotDetail: Sendable {
    let name: String?
    let localizedName: String?
    let episode: String?
    let timecode: String?
    let note: String?
    let credit: String?
    let originURL: URL?
    let contributorID: String?
    let imageReference: String?
    let catalogueOrigin: URL?
    let isFolder: Bool

    var sourceLink: URL? {
        guard let originURL, originURL.scheme?.lowercased() == "https",
              originURL.host?.isEmpty == false, originURL.user == nil, originURL.password == nil else { return nil }
        return originURL
    }
}

nonisolated struct AtlasFilter: Equatable, Sendable {
    var seriesID: String?
    var workID: Int?

    func matches(_ work: AtlasWork) -> Bool {
        if let workID, work.id != workID { return false }
        guard let seriesID else { return true }
        return AtlasSeries.containing(workID: work.id)?.id == seriesID
    }

    func search(_ works: [AtlasWork], query: String) -> [AtlasWork] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return works.filter { work in
            guard matches(work) else { return false }
            guard !query.isEmpty else { return true }
            let series = AtlasSeries.containing(workID: work.id)
            return [work.title, work.localizedTitle, series?.title].compactMap { $0 }
                .contains { $0.localizedStandardContains(query) }
        }
    }
}
