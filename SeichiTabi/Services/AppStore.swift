import CryptoKit
import Foundation
import OSLog
import SwiftData

@MainActor
enum AppStore {
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "SeichiTabi", category: "AppStore")

    static var schema: Schema {
        Schema([Guide.self, GuidePlace.self, SavedPlace.self, VisitLog.self])
    }

    static var storeURL: URL {
        URL.applicationSupportDirectory
            .appending(path: "SeichiTabi", directoryHint: .isDirectory)
            .appending(path: "SeichiTabi.store")
    }

    static var legacyStoreURL: URL {
        URL.applicationSupportDirectory.appending(path: "default.store")
    }

    static var legacyBackupDirectory: URL {
        URL.applicationSupportDirectory
            .appending(path: "SeichiTabi", directoryHint: .isDirectory)
            .appending(path: "LegacyStoreBackup", directoryHint: .isDirectory)
    }

    static func open(at url: URL? = nil) throws -> ModelContainer {
        let target = url ?? storeURL
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)

        if url == nil {
            try backupLegacyStoreIfNeeded()
        }

        let configuration = ModelConfiguration(schema: schema, url: target)
        let container = try ModelContainer(for: schema, configurations: configuration)

        if url == nil {
            // Atlas favorites are a small independent migration from UserDefaults. A failure here must not
            // make the whole library unavailable.
            do {
                try AtlasFavoritesImporter.importIfNeeded(in: container)
            } catch {
                logger.error("Atlas favorites import failed; it will retry on the next launch: \(error.localizedDescription, privacy: .public)")
            }
        }
        return container
    }

    private struct BackupFile: Codable, Equatable {
        let path: String
        let size: UInt64
        let sha256: String
    }

    /// A complete snapshot is published only after every old-store file has been copied and checked.
    /// Incomplete attempts and the original store are left untouched for recovery.
    static func backupLegacyStoreIfNeeded(
        legacyStore: URL? = nil,
        backupDirectory: URL? = nil,
        copy: (URL, URL) throws -> Void = { try FileManager.default.copyItem(at: $0, to: $1) }
    ) throws {
        let fileManager = FileManager.default
        let source = legacyStore ?? legacyStoreURL
        let directory = backupDirectory ?? legacyBackupDirectory
        guard fileManager.fileExists(atPath: source.path) else { return }
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)

        let snapshots = try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        for snapshot in snapshots where snapshot.lastPathComponent.hasPrefix("snapshot-") {
            let manifest = snapshot.appending(path: "manifest.json")
            guard let data = try? Data(contentsOf: manifest),
                  let files = try? JSONDecoder().decode([BackupFile].self, from: data),
                  files.contains(where: { $0.path == source.lastPathComponent }),
                  (try? backupFiles(in: snapshot)) == files else { continue }
            return
        }

        let parent = source.deletingLastPathComponent()
        let names = try fileManager.contentsOfDirectory(atPath: parent.path).filter {
            $0 == source.lastPathComponent || $0.hasPrefix(source.lastPathComponent + "-")
                || $0.hasPrefix(source.lastPathComponent + "_")
                || $0.hasPrefix(source.lastPathComponent + ".")
        }.sorted()
        let originals = names.map { parent.appending(path: $0) }
        let before = try backupFiles(at: originals, relativeTo: parent)
        let id = UUID().uuidString
        let staging = directory.appending(path: ".incomplete-\(id)", directoryHint: .isDirectory)
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
        for original in originals {
            try copy(original, staging.appending(path: original.lastPathComponent))
        }
        let after = try backupFiles(at: originals, relativeTo: parent)
        let copied = try backupFiles(in: staging)
        guard before == after, before == copied else {
            logger.error("Legacy backup copy mismatch; the incomplete snapshot was preserved")
            throw CocoaError(.fileReadCorruptFile)
        }
        let manifest = try JSONEncoder().encode(copied)
        try manifest.write(to: staging.appending(path: "manifest.json"), options: .atomic)
        try fileManager.moveItem(at: staging, to: directory.appending(path: "snapshot-\(id)"))
    }

    private static func backupFiles(in directory: URL) throws -> [BackupFile] {
        let entries = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent != "manifest.json" }
        return try backupFiles(at: entries, relativeTo: directory)
    }

    private static func backupFiles(at roots: [URL], relativeTo base: URL) throws -> [BackupFile] {
        let manager = FileManager.default
        let basePath = base.resolvingSymlinksInPath().path + "/"
        var files: [BackupFile] = []
        for root in roots {
            var isDirectory: ObjCBool = false
            guard manager.fileExists(atPath: root.path, isDirectory: &isDirectory) else {
                throw CocoaError(.fileNoSuchFile)
            }
            let entries: [URL]
            if isDirectory.boolValue {
                guard let enumerator = manager.enumerator(at: root,
                                                          includingPropertiesForKeys: [.isRegularFileKey]) else {
                    throw CocoaError(.fileReadUnknown)
                }
                entries = enumerator.allObjects.compactMap { $0 as? URL }
            } else {
                entries = [root]
            }
            for file in entries {
                let values = try file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                guard values.isRegularFile == true else { continue }
                guard let size = values.fileSize else { throw CocoaError(.fileReadUnknown) }
                let path = file.resolvingSymlinksInPath().path
                guard path.hasPrefix(basePath) else { throw CocoaError(.fileReadUnknown) }
                files.append(BackupFile(path: String(path.dropFirst(basePath.count)),
                                        size: UInt64(size), sha256: try checksum(file)))
            }
        }
        return files.sorted { $0.path < $1.path }
    }

    private static func checksum(_ file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA256()
        while let chunk = try handle.read(upToCount: 1024 * 1024), !chunk.isEmpty {
            hash.update(data: chunk)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
