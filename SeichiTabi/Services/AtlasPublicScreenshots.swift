import Foundation

nonisolated struct AtlasPublicScreenshot {
    let id: AnitabiSourceKey
    let title: String?
    let imageURL: URL
    /// The same validated image URL without the preview size plan.
    let highResolutionImageURL: URL?
    let credit: String
    let sourceURL: URL

    init?(workID: Int, point: AnitabiDetailPoint) {
        guard let id = AnitabiSourceKey(bangumiID: workID, pointID: point.id),
              let credit = point.origin?.trimmingCharacters(in: .whitespacesAndNewlines), !credit.isEmpty,
              let source = point.originURL, let sourceURL = URL(string: source),
              sourceURL.scheme == "https", sourceURL.host?.isEmpty == false,
              sourceURL.user == nil, sourceURL.password == nil,
              let reference = point.image, var components = URLComponents(string: reference),
              components.scheme == "https", components.host == "image.anitabi.cn",
              components.port == nil, components.user == nil, components.password == nil,
              components.fragment == nil else { return nil }

        let path = components.path.split(separator: "/")
        let work = Substring(String(workID))
        let standardPath = path.count == 3 && path[0] == "points" && path[1] == work
        let userPath = path.count == 6 && path[0] == "user" && path[2] == "bangumi"
            && path[3] == work && path[4] == "points"
        // The point ID comes from the API row. The CDN can use hashed or legacy filenames.
        guard standardPath || userPath, !path.contains("..") else { return nil }

        components.queryItems = [URLQueryItem(name: "plan", value: "h360")]
        guard let imageURL = components.url else { return nil }
        components.queryItems = nil
        self.id = id
        let title = (point.cn ?? point.name).trimmingCharacters(in: .whitespacesAndNewlines)
        self.title = title.isEmpty ? nil : title
        self.imageURL = imageURL
        self.highResolutionImageURL = components.url
        self.credit = credit
        self.sourceURL = sourceURL
    }
}

final class AtlasPublicScreenshots {
    private let fetch: (Int) async throws -> [AnitabiDetailPoint]
    private var pending: [Int: Task<[AnitabiSourceKey: AtlasPublicScreenshot], Error>] = [:]
    // A work lookup serves consecutive spots in the same area without repeated API calls.
    private var cachedWork: (id: Int, points: [AnitabiSourceKey: AtlasPublicScreenshot])?

    init(fetch: @escaping (Int) async throws -> [AnitabiDetailPoint]) {
        self.fetch = fetch
    }

    static func preview() -> AtlasPublicScreenshots? {
        #if DEBUG
        let service = AnitabiAPIService()
        return AtlasPublicScreenshots { try await service.fetchDetails(subjectID: $0, onlyWithImages: true) }
        #else
        return nil
        #endif
    }

    nonisolated static func pointMapURL(for point: AnitabiSourceKey) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "anitabi.cn"
        components.path = "/map"
        components.queryItems = [
            URLQueryItem(name: "bangumiId", value: String(point.bangumiID)),
            URLQueryItem(name: "pid", value: point.pointID)
        ]
        return components.url
    }

    private var previewRetryAfter: [Int: Date] = [:]

    func previewReference(for point: AnitabiSourceKey) async -> AtlasPublicScreenshot? {
        let id = point.bangumiID
        guard hasMetadata(for: id) || Date() >= (previewRetryAfter[id] ?? .distantPast) else { return nil }
        do {
            let result = try await reference(for: point)
            previewRetryAfter[id] = nil
            return result
        } catch {
            if !Task.isCancelled { previewRetryAfter[id] = Date().addingTimeInterval(60) }
            return nil
        }
    }

    func hasMetadata(for workID: Int) -> Bool {
        cachedWork?.id == workID
    }

    func reference(for point: AnitabiSourceKey) async throws -> AtlasPublicScreenshot? {
        if let cachedWork, cachedWork.id == point.bangumiID { return cachedWork.points[point] }
        let id = point.bangumiID
        if let task = pending[id] {
            return try await task.value[point]
        }
        let task = Task { [fetch] in
            var images: [AnitabiSourceKey: AtlasPublicScreenshot] = [:]
            for row in try await fetch(id) {
                if let screenshot = AtlasPublicScreenshot(workID: id, point: row) {
                    images[screenshot.id] = screenshot
                }
            }
            return images
        }
        pending[id] = task
        defer { pending[id] = nil }
        let images = try await task.value
        cachedWork = (id, images)
        try Task.checkCancellation()
        return images[point]
    }
}
