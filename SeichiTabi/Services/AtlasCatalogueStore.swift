import CryptoKit
import Foundation

actor AtlasCatalogueStore {
    nonisolated enum LoadError: LocalizedError {
        case unavailable
        case needsIndex
        case invalidIndex
        case invalidDetails
        case unmatchedDetails

        var errorDescription: String? {
            switch self {
            case .unavailable: "The local Atlas cache is unavailable."
            case .needsIndex: "Import the coordinate index before importing details."
            case .invalidIndex: "This file is not a valid Anitabi coordinate index."
            case .invalidDetails: "This file is not a valid Anitabi detail shard."
            case .unmatchedDetails: "The detail shard has no matching locations in the coordinate index."
            }
        }
    }

    private nonisolated struct Validator: Codable {
        let origin: URL
        let etag: String?
        let checkedAt: Date
        let revision: String

        func isFresh(at now: Date) -> Bool {
            let age = now.timeIntervalSince(checkedAt)
            return age >= 0 && age < 24 * 60 * 60
        }
    }

    private nonisolated struct CachedShard: Codable {
        let data: Data
        let validator: Validator
    }

    nonisolated static let shardIDs = 0..<7

    private let directory: URL?
    private let bundledIndexURL: URL?
    private var index: AtlasIndex?
    private var details: [AnitabiSourceKey: AtlasSpotDetail]?
    private var remoteDetails: [Int: [AnitabiSourceKey: AtlasSpotDetail]] = [:]

    init(directory: URL?, bundledIndexURL: URL? = nil) {
        self.directory = directory
        self.bundledIndexURL = bundledIndexURL
    }

    nonisolated static func local() -> AtlasCatalogueStore {
        let directory = URL.cachesDirectory.appendingPathComponent("AtlasCatalogue", isDirectory: true)
        #if DEBUG
        let bundledIndexURL = Bundle.main.url(forResource: "atlas-local-index", withExtension: "json")
        return AtlasCatalogueStore(directory: directory, bundledIndexURL: bundledIndexURL)
        #else
        return AtlasCatalogueStore(directory: directory)
        #endif
    }

    func loadIndex() throws -> AtlasIndex? {
        if let index { return index }
        do {
            if let file = directory?.appendingPathComponent("index.json"), let data = try cachedData(at: file) {
                let parsed = try Self.parseIndex(data)
                index = parsed
                return parsed
            }
        } catch where bundledIndexURL != nil {
            // A bad cache must not prevent startup with a valid local sample.
        }

        guard let bundledIndexURL else { return nil }
        let data = try Data(contentsOf: bundledIndexURL)
        let parsed = try Self.parseIndex(data)
        if let directory {
            // A personal Debug install can seed the same local cache used by later build configurations.
            try? saveIndex(data, parsed: parsed, in: directory)
        }
        index = parsed
        return parsed
    }

    func importIndex(from url: URL) throws -> AtlasIndex {
        guard let directory else { throw LoadError.unavailable }
        let data = try readSample(at: url)
        let parsed = try Self.parseIndex(data)
        try saveIndex(data, parsed: parsed, in: directory)
        return parsed
    }

    private func saveIndex(_ data: Data, parsed: AtlasIndex, in directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: directory.appendingPathComponent("index.json"), options: .atomic)
        if parsed.revision != index?.revision {
            details = nil
            remoteDetails = [:]
        }
        index = parsed
    }

    func importDetails(from url: URL) throws -> Int {
        guard let index = try loadIndex(), let file = detailFile(for: index) else { throw LoadError.needsIndex }
        let data = try readSample(at: url)
        let parsed = try Self.parseDetails(data, for: index)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
        details = parsed
        return parsed.count
    }

    func detail(for id: AnitabiSourceKey) throws -> AtlasSpotDetail? {
        guard let index = try loadIndex() else { return nil }
        if details == nil, let file = detailFile(for: index) {
            details = try cachedData(at: file).map { try Self.parseDetails($0, for: index) } ?? [:]
        }
        if let local = details?[id] { return local }
        for shard in Self.shardIDs {
            if remoteDetails[shard] == nil {
                let cached = cachedShard(shard)
                remoteDetails[shard] = cached.flatMap {
                    try? Self.parseDetails($0.data, for: index, origin: $0.validator.origin)
                } ?? [:]
            }
            if let match = remoteDetails[shard]?[id] { return match }
        }
        return nil
    }

    func refreshIndex(using client: AnitabiAtlasClient, force: Bool, now: Date = .now)
        async throws -> (index: AtlasIndex, origin: URL) {
        guard let directory else { throw LoadError.unavailable }
        let previous = try? loadIndex()
        let stampFile = directory.appendingPathComponent("index-validator.json")
        let stamp = readCache(Validator.self, from: stampFile)
        let usable = stamp.flatMap { $0.revision == previous?.revision ? $0 : nil }
        if let previous, let usable, client.origins.contains(usable.origin), !force, usable.isFresh(at: now) {
            return (previous, usable.origin)
        }

        var failure: Error = LoadError.unavailable
        for origin in client.origins {
            do {
                let etag = usable?.origin == origin ? usable?.etag : nil
                let response = try await client.fetch("g.json", from: origin, etag: etag)
                try Task.checkCancellation()
                let current: AtlasIndex
                if response.status == 304 {
                    guard let previous, etag != nil else { throw AnitabiAtlasClient.FetchError.unexpectedNotModified }
                    current = previous
                } else {
                    current = try Self.parseIndex(response.data)
                    guard current.modified >= (previous?.modified ?? 0) else { throw AnitabiAtlasClient.FetchError.olderIndex }
                    try saveIndex(response.data, parsed: current, in: directory)
                }
                let validator = Validator(origin: origin, etag: response.etag ?? (response.status == 304 ? etag : nil),
                                          checkedAt: now, revision: current.revision)
                // An interrupted stamp write leaves the validated body usable. A mismatched stamp will not be reused.
                try? JSONEncoder().encode(validator).write(to: stampFile, options: .atomic)
                return (current, origin)
            } catch {
                try Task.checkCancellation()
                failure = error
            }
        }
        throw failure
    }

    func refreshShard(_ shard: Int, using client: AnitabiAtlasClient, origin: URL, revision: String,
                      force: Bool, now: Date = .now) async throws -> Bool {
        guard let index, index.revision == revision, let file = shardFile(shard) else { return false }
        let cached = cachedShard(shard)
        let stamp = cached?.validator
        let sameOrigin = stamp?.origin == origin
        if sameOrigin, stamp?.revision == revision, !force, stamp?.isFresh(at: now) == true { return false }
        let usable = cached.flatMap { try? Self.parseDetails($0.data, for: index, origin: $0.validator.origin) }
        let etag = sameOrigin && usable != nil ? stamp?.etag : nil
        let response = try await client.fetch("g\(shard).json", from: origin, etag: etag)
        try Task.checkCancellation()
        guard self.index?.revision == revision else { return false }
        let data: Data
        let parsed: [AnitabiSourceKey: AtlasSpotDetail]
        if response.status == 304 {
            guard let cached, let usable, etag != nil else {
                throw AnitabiAtlasClient.FetchError.unexpectedNotModified
            }
            data = cached.data
            parsed = usable
        } else {
            data = response.data
            parsed = try Self.parseDetails(data, for: index, origin: origin)
        }
        let validator = Validator(origin: origin, etag: response.etag ?? (response.status == 304 ? etag : nil),
                                  checkedAt: now, revision: revision)
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try encoder.encode(CachedShard(data: data, validator: validator)).write(to: file, options: .atomic)
        remoteDetails[shard] = parsed
        return response.status == 200
    }

    private func shardFile(_ shard: Int) -> URL? {
        directory?.appendingPathComponent("g\(shard)-cache.plist")
    }

    private func cachedShard(_ shard: Int) -> CachedShard? {
        guard let file = shardFile(shard), let data = try? cachedData(at: file) else { return nil }
        return try? PropertyListDecoder().decode(CachedShard.self, from: data)
    }

    private func readCache<Value: Decodable>(_ type: Value.Type, from file: URL) -> Value? {
        guard let data = try? cachedData(at: file) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    func markers(in viewport: AtlasViewport, filter: AtlasFilter, focused: AnitabiSourceKey?,
                 display: AtlasViewport.SpotDisplay = .normal) -> [AtlasPoint] {
        guard let index, !Task.isCancelled else { return [] }
        return viewport.markers(in: index.works, filter: filter, focused: focused, display: display)
    }

    private func detailFile(for index: AtlasIndex) -> URL? {
        // The upstream detail file has no index version. Keep it scoped to the index it was imported against.
        directory?.appendingPathComponent("details-\(index.revision).json")
    }

    private func readSample(at url: URL) throws -> Data {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try Data(contentsOf: url)
    }

    private func cachedData(at url: URL) throws -> Data? {
        do {
            return try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        }
    }

    private static func parseIndex(_ data: Data) throws -> AtlasIndex {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [Any], root.count >= 3,
              let rows = root[0] as? [[Any]], !rows.isEmpty,
              let pageSize = root[1] as? Int, pageSize > 0,
              let modified = root[2] as? Double, modified > 0 else { throw LoadError.invalidIndex }

        var workIDs: Set<Int> = []
        var works: [AtlasWork] = []
        works.reserveCapacity(rows.count)
        for row in rows {
            guard row.count > 12, let workID = row[0] as? Int, workID > 0, workIDs.insert(workID).inserted,
                  let title = text(in: row, at: 3) ?? text(in: row, at: 1),
                  let flat = row[12] as? [Any], flat.count.isMultiple(of: 4) else { throw LoadError.invalidIndex }
            var points: [AtlasPoint] = []
            var keys: Set<AnitabiSourceKey> = []
            points.reserveCapacity(flat.count / 4)
            for offset in stride(from: 0, to: flat.count, by: 4) {
                guard let pointID = flat[offset] as? String, let id = AnitabiSourceKey(bangumiID: workID, pointID: pointID),
                      keys.insert(id).inserted, let lat = flat[offset + 1] as? Double,
                      let lon = flat[offset + 2] as? Double, let priority = flat[offset + 3] as? Int else {
                    throw LoadError.invalidIndex
                }
                let coordinate = SpotCoordinate(latitude: lat, longitude: lon)
                guard coordinate.isValid else { throw LoadError.invalidIndex }
                points.append(AtlasPoint(id: id, coordinate: coordinate, priority: priority))
            }
            works.append(AtlasWork(id: workID, title: title, localizedTitle: text(in: row, at: 1), points: points))
        }

        guard works.contains(where: { !$0.points.isEmpty }) else { throw LoadError.invalidIndex }
        let revision = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return AtlasIndex(revision: revision, modified: modified, works: works)
    }

    private static func parseDetails(_ data: Data, for index: AtlasIndex, origin: URL? = nil) throws -> [AnitabiSourceKey: AtlasSpotDetail] {
        guard let cells = try? JSONSerialization.jsonObject(with: data) as? [[Any]], !cells.isEmpty else {
            throw LoadError.invalidDetails
        }
        var parsed: [AnitabiSourceKey: AtlasSpotDetail] = [:]
        for cell in cells {
            guard cell.count >= 4, let workID = cell[0] as? Int, let rows = cell[2] as? [[Any]] else {
                throw LoadError.invalidDetails
            }
            guard let work = index.worksByID[workID] else { continue }
            let keys = Set(work.points.map(\.id))
            for row in rows {
                guard row.count >= 14, let pointID = row[0] as? String,
                      let id = AnitabiSourceKey(bangumiID: workID, pointID: pointID) else { throw LoadError.invalidDetails }
                guard keys.contains(id) else { continue }
                guard parsed[id] == nil else { throw LoadError.invalidDetails }
                parsed[id] = AtlasSpotDetail(
                    name: text(in: row, at: 1),
                    localizedName: text(in: row, at: 13),
                    episode: label(in: row, at: 8),
                    timecode: label(in: row, at: 9),
                    note: text(in: row, at: 10),
                    credit: text(in: row, at: 11),
                    originURL: text(in: row, at: 12).flatMap(URL.init(string:)),
                    contributorID: label(in: row, at: 5).flatMap { $0 == "0" ? nil : $0 },
                    imageReference: text(in: row, at: 6),
                    catalogueOrigin: origin,
                    isFolder: row[3] as? Int == 1
                )
            }
        }
        guard !parsed.isEmpty else { throw LoadError.unmatchedDetails }
        return parsed
    }

    private static func text(in row: [Any], at offset: Int) -> String? {
        guard let text = row[offset] as? String else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func label(in row: [Any], at offset: Int) -> String? {
        if let string = text(in: row, at: offset) { return string }
        return (row[offset] as? Int).map(String.init)
    }
}
