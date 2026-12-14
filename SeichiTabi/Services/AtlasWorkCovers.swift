import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

actor AtlasWorkCovers {
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForResource = 15
        return URLSession(configuration: configuration, delegate: RejectHTTPRedirects(), delegateQueue: nil)
    }()

    nonisolated static let defaultDirectory = URL.cachesDirectory
        .appending(path: "AtlasCovers", directoryHint: .isDirectory)
    nonisolated static let maxDiskBytes = 50 * 1024 * 1024

    private let send: @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)
    private let directory: URL
    private let cache = NSCache<NSNumber, CGImage>()
    private var retryAfter: [Int: Date] = [:]
    private var pausedUntil = Date.distantPast
    private var pending: [Int: Task<CGImage?, Never>] = [:]

    init(send: @escaping @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse),
         directory: URL? = nil) {
        self.send = send
        self.directory = directory ?? Self.defaultDirectory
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

    /// One app-wide instance so Atlas and Place maps share the in-memory and
    /// disk cover cache instead of building a second cache.
    nonisolated static let shared: AtlasWorkCovers? = preview()

    func cover(for workID: Int, now: Date = .now) async -> CGImage? {
        guard workID > 0, !Task.isCancelled else { return nil }
        let key = NSNumber(value: workID)
        if let image = cache.object(forKey: key) { return image }
        if let task = pending[workID] { return await task.value }

        let task = Task { [weak self] in
            await self?.loadAndCache(workID: workID, now: now)
        }
        pending[workID] = task
        let result = await task.value
        pending[workID] = nil
        return result
    }

    private func loadAndCache(workID: Int, now: Date) async -> CGImage? {
        let key = NSNumber(value: workID)

        // Disk cache first, so previously downloaded covers still work offline even if NSCache was evicted.
        if let image = Self.diskImage(workID: workID, in: directory) {
            try? Task.checkCancellation()
            cache.setObject(image, forKey: key, cost: image.bytesPerRow * image.height)
            return image
        }

        guard now >= pausedUntil, now >= (retryAfter[workID] ?? .distantPast) else { return nil }
        do {
            let image = try await fetch(workID, now: now)
            try Task.checkCancellation()
            cache.setObject(image, forKey: key, cost: image.bytesPerRow * image.height)
            retryAfter.removeValue(forKey: workID)
            // Disk write is best-effort; a failure must not hide an otherwise loaded cover.
            Self.writeDiskImage(image, workID: workID, in: directory)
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

    private static func fileURL(workID: Int, in directory: URL) -> URL {
        directory.appending(path: "\(workID).jpg")
    }

    private nonisolated static func diskImage(workID: Int, in directory: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(fileURL(workID: workID, in: directory) as CFURL, nil) else {
            return nil
        }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    private nonisolated static func writeDiskImage(_ image: CGImage, workID: Int, in directory: URL) {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data, UTType.jpeg.identifier as CFString, 1, nil
        ) else { return }
        CGImageDestinationAddImage(destination, image, [
            kCGImageDestinationLossyCompressionQuality: 0.8
        ] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return }

        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try (data as Data).write(to: fileURL(workID: workID, in: directory), options: .atomic)
            enforceLimit(in: directory)
        } catch {
            // Best-effort: a cache write failure must not fail the cover load.
        }
    }

    private nonisolated static func enforceLimit(in directory: URL) {
        let manager = FileManager.default
        guard let files = try? manager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return }

        var total = 0
        var sized: [(url: URL, size: Int, date: Date)] = []
        for file in files {
            let values = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let size = values?.fileSize ?? 0
            total += size
            sized.append((file, size, values?.contentModificationDate ?? .distantPast))
        }
        guard total > maxDiskBytes else { return }
        for file in sized.sorted(by: { $0.date < $1.date }) where total > maxDiskBytes {
            try? manager.removeItem(at: file.url)
            total -= file.size
        }
    }
}
