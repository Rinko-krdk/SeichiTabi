import CryptoKit
import UniformTypeIdentifiers
import CoreGraphics
import Foundation
import ImageIO

nonisolated struct AtlasArtwork: Sendable {
    let image: CGImage
    let credit: String
    let source: String

    static func thumbnail(from source: CGImageSource, maxPixels: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels
        ] as CFDictionary)
    }
}

/// Original bytes of a bundled sample screenshot, kept for comparison export.
nonisolated struct AtlasLocalScreenshot: Sendable {
    let data: Data
    let credit: String
    let source: String
}

actor AtlasLocalMedia {
    private nonisolated struct Asset: Decodable {
        let file: String
        let credit: String
        let source: String
    }

    private nonisolated struct Manifest: Decodable {
        struct Icon: Decodable {
            let bangumiID: Int
            let asset: Asset
        }

        struct Screenshot: Decodable {
            let bangumiID: Int
            let pointID: String
            let asset: Asset
        }

        let icons: [Icon]
        let screenshots: [Screenshot]
    }

    private let directory: URL?
    private var hasReadManifest = false
    private var iconAssets: [Int: Asset] = [:]
    private var screenshotAssets: [AnitabiSourceKey: Asset] = [:]
    private var iconImages: [Int: AtlasArtwork?] = [:]

    static let previewPixels = 320
    private let previews = NSCache<NSString, CGImage>()
    private var pending: [String: Task<CGImage?, Never>] = [:]

    private let previewDirectory: URL
    private let diskBudget: Int
    private var writesUntilTrim = 0
    private var retryAfter: [String: Date] = [:]

    init(directory: URL?, previewDirectory: URL = URL.cachesDirectory.appending(path: "AtlasSpotThumbnails"),
         diskBudget: Int = 100 * 1024 * 1024) {
        self.previewDirectory = previewDirectory
        self.diskBudget = diskBudget
        previews.totalCostLimit = 16 * 1024 * 1024
        self.directory = directory
    }

    nonisolated static func local() -> Self {
        #if DEBUG
        return Self(directory: Bundle.main.url(forResource: "AtlasLocalMedia", withExtension: "bundle"))
        #else
        return Self(directory: nil)
        #endif
    }

    func icons(for workIDs: Set<Int>) -> [Int: AtlasArtwork] {
        readManifest()
        var visible: [Int: AtlasArtwork] = [:]
        for id in workIDs where !Task.isCancelled {
            guard let asset = iconAssets[id] else { continue }
            if iconImages[id] == nil {
                iconImages.updateValue(image(for: asset, maxPixels: 128), forKey: id)
            }
            visible[id] = iconImages[id] ?? nil
        }
        return visible
    }

    func screenshot(for pointID: AnitabiSourceKey) -> AtlasArtwork? {
        readManifest()
        guard let asset = screenshotAssets[pointID], !Task.isCancelled else { return nil }
        return image(for: asset, maxPixels: 1_200)
    }

    func localPreview(for point: AnitabiSourceKey, maxPixels: Int) -> CGImage? {
        readManifest()
        guard !Task.isCancelled, let asset = screenshotAssets[point] else { return nil }
        let key = "local-\(maxPixels)-\(asset.file)"
        if let cached = previews.object(forKey: key as NSString) { return cached }
        guard let preview = image(for: asset, maxPixels: maxPixels)?.image else { return nil }
        cache(preview, key: key)
        return preview
    }

    private nonisolated struct PublicPreview: Codable {
        let key: String
        let title: String?
    }

    private func digest(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func spotKey(_ point: AnitabiSourceKey) -> String {
        digest("\(point.bangumiID):\(point.pointID)")
    }

    // Public URLs otherwise require a network lookup after every cold launch.
    private var publicIndex: [String: PublicPreview] = [:]

    func cachedPublicPreview(for point: AnitabiSourceKey) -> (CGImage, String?)? {
        let spot = spotKey(point)
        if publicIndex[spot] == nil,
           let data = try? Data(contentsOf: previewDirectory.appending(path: spot + ".json")) {
            publicIndex[spot] = try? JSONDecoder().decode(PublicPreview.self, from: data)
        }
        guard let entry = publicIndex[spot], entry.key.hasPrefix(spot + "-"),
              entry.key.count == 129, entry.key.suffix(64).allSatisfy(\.isHexDigit),
              let image = cachedPreview(entry.key) else { return nil }
        return (image, entry.title)
    }

    private func cachedPreview(_ key: String) -> CGImage? {
        if let cached = previews.object(forKey: key as NSString) { return cached }
        let file = previewDirectory.appending(path: key + ".jpg")
        guard let data = try? Data(contentsOf: file),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = AtlasArtwork.thumbnail(from: source, maxPixels: Self.previewPixels) else { return nil }
        cache(image, key: key)
        return image
    }

    func remotePreview(for point: AnitabiSourceKey, url: URL, publicReference: AtlasPublicScreenshot? = nil,
                       load: @escaping @Sendable () async throws -> Data) async -> CGImage? {
        guard !Task.isCancelled else { return nil }
        let spot = spotKey(point)
        let key = spot + "-" + digest(url.absoluteString)
        if let cached = cachedPreview(key) { return cached }
        if let task = pending[key] { return await task.value }
        guard Date() >= (retryAfter[key] ?? .distantPast) else { return nil }
        let task = Task<CGImage?, Never> {
            guard let data = try? await load(),
                  let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            return AtlasArtwork.thumbnail(from: source, maxPixels: Self.previewPixels)
        }
        pending[key] = task
        let preview = await task.value
        pending[key] = nil
        guard let preview else {
            retryAfter[key] = Date().addingTimeInterval(60)
            return nil
        }
        retryAfter[key] = nil
        cache(preview, key: key)
        writePreview(preview, key: key, spot: spot, reference: publicReference)
        return preview
    }

    private func writePreview(_ image: CGImage, key: String, spot: String, reference: AtlasPublicScreenshot?) {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
        else { return }
        CGImageDestinationAddImage(destination, image, [
            kCGImageDestinationLossyCompressionQuality: 0.85
        ] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return }
        do {
            try FileManager.default.createDirectory(at: previewDirectory, withIntermediateDirectories: true)
            try (data as Data).write(to: previewDirectory.appending(path: key + ".jpg"), options: .atomic)
            if let reference {
                let entry = PublicPreview(key: key, title: reference.title)
                publicIndex[spot] = entry
                try JSONEncoder().encode(entry).write(to: previewDirectory.appending(path: spot + ".json"), options: .atomic)
            }
            if writesUntilTrim == 0 {
                trimPreviews()
                writesUntilTrim = 31
            } else {
                writesUntilTrim -= 1
            }
        } catch {
            // A full or unavailable cache must not hide a successfully decoded scene.
        }
    }

    private func trimPreviews() {
        let manager = FileManager.default
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        guard let files = try? manager.contentsOfDirectory(at: previewDirectory,
            includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]) else { return }
        var entries: [(url: URL, size: Int, date: Date)] = []
        var total = 0
        for file in files where ["jpg", "json"].contains(file.pathExtension) {
            guard let info = try? file.resourceValues(forKeys: keys), info.isRegularFile == true,
                  let size = info.fileSize else { continue }
            entries.append((file, size, info.contentModificationDate ?? .distantPast))
            total += size
        }
        guard total > diskBudget else { return }
        for entry in entries.sorted(by: { $0.date < $1.date }) where total > diskBudget {
            if (try? manager.removeItem(at: entry.url)) != nil { total -= entry.size }
        }
    }

    private func cache(_ image: CGImage, key: String) {
        previews.setObject(image, forKey: key as NSString, cost: image.bytesPerRow * image.height)
    }

    func screenshotData(for pointID: AnitabiSourceKey) -> AtlasLocalScreenshot? {
        readManifest()
        guard let asset = screenshotAssets[pointID], !Task.isCancelled else { return nil }
        let credit = asset.credit.trimmingCharacters(in: .whitespacesAndNewlines)
        let source = asset.source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !credit.isEmpty, !source.isEmpty, let file = fileURL(for: asset),
              let data = try? Data(contentsOf: file), !data.isEmpty,
              data.count <= 8 * 1024 * 1024 else { return nil }
        return AtlasLocalScreenshot(data: data, credit: credit, source: source)
    }

    private func readManifest() {
        guard !hasReadManifest else { return }
        hasReadManifest = true
        guard let directory,
              let data = try? Data(contentsOf: directory.appendingPathComponent("manifest.json")),
              let manifest = try? JSONDecoder().decode(Manifest.self, from: data) else { return }

        for entry in manifest.icons where entry.bangumiID > 0 && iconAssets[entry.bangumiID] == nil {
            iconAssets[entry.bangumiID] = entry.asset
        }
        for entry in manifest.screenshots {
            guard let id = AnitabiSourceKey(bangumiID: entry.bangumiID, pointID: entry.pointID),
                  screenshotAssets[id] == nil else { continue }
            screenshotAssets[id] = entry.asset
        }
    }

    private func image(for asset: Asset, maxPixels: Int) -> AtlasArtwork? {
        let credit = asset.credit.trimmingCharacters(in: .whitespacesAndNewlines)
        let source = asset.source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !credit.isEmpty, !source.isEmpty, let file = fileURL(for: asset),
              let imageSource = CGImageSourceCreateWithURL(file as CFURL, nil),
              let thumbnail = AtlasArtwork.thumbnail(from: imageSource, maxPixels: maxPixels) else { return nil }
        return AtlasArtwork(image: thumbnail, credit: credit, source: source)
    }

    private func fileURL(for asset: Asset) -> URL? {
        guard let directory else { return nil }
        let file = directory.appendingPathComponent(asset.file)
        guard file.lastPathComponent == asset.file,
              ["png", "jpg", "jpeg", "heic", "webp"].contains(file.pathExtension.lowercased()),
              file.resolvingSymlinksInPath().deletingLastPathComponent().path == directory.resolvingSymlinksInPath().path else {
            return nil
        }
        return file
    }
}
