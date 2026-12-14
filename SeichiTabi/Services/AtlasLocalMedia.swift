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

    init(directory: URL?) {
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
