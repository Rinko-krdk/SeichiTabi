import CoreGraphics
import Foundation
import ImageIO

actor AtlasWorkCovers {
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForResource = 15
        return URLSession(configuration: configuration, delegate: RejectHTTPRedirects(), delegateQueue: nil)
    }()

    private let send: @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)
    private let cache = NSCache<NSNumber, CGImage>()
    private var retryAfter: [Int: Date] = [:]
    private var pausedUntil = Date.distantPast

    init(send: @escaping @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)) {
        self.send = send
        cache.countLimit = 128
        cache.totalCostLimit = 8 * 1024 * 1024
    }

    nonisolated static func preview() -> AtlasWorkCovers? {
        #if DEBUG
        return AtlasWorkCovers { request in
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            return (data, http)
        }
        #else
        return nil
        #endif
    }

    func cover(for workID: Int, now: Date = .now) async -> CGImage? {
        guard workID > 0, !Task.isCancelled else { return nil }
        let key = NSNumber(value: workID)
        if let image = cache.object(forKey: key) { return image }
        guard now >= pausedUntil, now >= (retryAfter[workID] ?? .distantPast) else { return nil }

        do {
            let image = try await fetch(workID, now: now)
            try Task.checkCancellation()
            cache.setObject(image, forKey: key, cost: image.bytesPerRow * image.height)
            retryAfter.removeValue(forKey: workID)
            return image
        } catch {
            if !Task.isCancelled { retryAfter[workID] = now.addingTimeInterval(60) }
            return nil
        }
    }

    private func fetch(_ workID: Int, now: Date) async throws -> CGImage {
        let url = URL(string: "https://api.bgm.tv/v0/subjects/\(workID)/image?type=small")!
        let (_, redirect) = try await send(Self.request(for: url))
        try checkRateLimit(redirect, now: now)
        guard redirect.statusCode == 302,
              let location = redirect.value(forHTTPHeaderField: "Location"),
              let coverURL = URL(string: location),
              coverURL.scheme == "https", coverURL.host == "lain.bgm.tv",
              coverURL.port == nil, coverURL.user == nil, coverURL.password == nil,
              coverURL.path.contains("/pic/cover/") else { throw URLError(.badServerResponse) }

        let (data, response) = try await send(Self.request(for: coverURL))
        try checkRateLimit(response, now: now)
        guard response.statusCode == 200, response.mimeType?.hasPrefix("image/") == true,
              data.count <= 2 * 1024 * 1024,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = AtlasArtwork.thumbnail(from: source, maxPixels: 128) else {
            throw URLError(.cannotDecodeContentData)
        }
        return image
    }

    private func checkRateLimit(_ response: HTTPURLResponse, now: Date) throws {
        try Task.checkCancellation()
        guard response.statusCode != 429 else {
            let seconds = response.value(forHTTPHeaderField: "Retry-After").flatMap(Int.init) ?? 60
            pausedUntil = now.addingTimeInterval(Double(max(60, seconds)))
            throw URLError(.resourceUnavailable)
        }
    }

    private static func request(for url: URL) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.setValue(AppProject.userAgent, forHTTPHeaderField: "User-Agent")
        return request
    }
}
