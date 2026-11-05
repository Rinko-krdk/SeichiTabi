import Foundation
import SwiftData

// A versioned value snapshot, independent of SwiftData's on-disk schema.
struct PilgrimageBackup: Codable {
    var format = "SeichiTabi"
    var version = 1
    var createdAt = Date()
    var plans: [Plan]

    struct Plan: Codable {
        var id: UUID
        var animeTitle: String
        var destination: String
        var date: Date
        var note: String?
        var isCompleted: Bool
        var hasStarted: Bool
        var coverImageURL: String?
        var spots: [Spot]
    }

    struct Spot: Codable {
        var name: String
        var address: String
        var note: String?
        var latitude: Double
        var longitude: Double
        var isFavorite: Bool
        var isVisited: Bool
        var imageURL: String?
        var photoData: Data?
        var referencePhotoData: Data?
        var anitabiBangumiID: Int?
        var anitabiPointID: String?
        var sourceAnimeTitle: String?
        var anitabiOrigin: String?
        var anitabiOriginURL: String?
        var logs: [Log]
    }

    struct Log: Codable {
        var id: UUID
        var date: Date
        var notes: String?
        var photoData: Data?
        var referencePhotoData: Data?
        var sourceAnimeTitleSnapshot: String?
    }

    var spotCount: Int { plans.reduce(0) { $0 + $1.spots.count } }
    var logCount: Int { plans.reduce(0) { $0 + $1.spots.reduce(0) { $0 + $1.logs.count } } }
}

enum BackupError: LocalizedError {
    case unsupportedFormat, invalidContents, conflictingLog, nonfiniteCoordinates

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat: "This isn't a supported SeichiTabi backup."
        case .invalidContents: "The backup contains duplicate IDs or invalid dates. No data was restored."
        case .conflictingLog: "A visit record ID already belongs to another local plan. No data was restored."
        case .nonfiniteCoordinates: "A spot contains a nonfinite coordinate. Correct its coordinates in the source app before backing up. No data was changed."
        }
    }
}

@MainActor
struct BackupService {
    private let persist: (ModelContext) throws -> Void

    init(persist: @escaping (ModelContext) throws -> Void = { try $0.save() }) {
        self.persist = persist
    }

    func export(from context: ModelContext) throws -> Data {
        let plans = try context.fetch(FetchDescriptor<PilgrimagePlan>(sortBy: [SortDescriptor(\.date)]))
        let backup = PilgrimageBackup(plans: plans.map { plan in
            PilgrimageBackup.Plan(id: plan.id, animeTitle: plan.animeTitle,
                destination: plan.destination, date: plan.date, note: plan.note,
                isCompleted: plan.isCompleted, hasStarted: plan.hasStarted, coverImageURL: plan.coverImageURL,
                spots: plan.spots.map { spot in
                    PilgrimageBackup.Spot(name: spot.name, address: spot.address, note: spot.note,
                        latitude: spot.latitude, longitude: spot.longitude, isFavorite: spot.isFavorite,
                        isVisited: spot.isVisited, imageURL: spot.imageURL, photoData: spot.photoData,
                        referencePhotoData: spot.referencePhotoData, anitabiBangumiID: spot.anitabiBangumiID,
                        anitabiPointID: spot.anitabiPointID, sourceAnimeTitle: spot.sourceAnimeTitle,
                        anitabiOrigin: spot.anitabiOrigin, anitabiOriginURL: spot.anitabiOriginURL,
                        logs: spot.visitLogs.map { log in
                            PilgrimageBackup.Log(id: log.id, date: log.date, notes: log.notes,
                                photoData: log.photoData, referencePhotoData: log.referencePhotoData,
                                sourceAnimeTitleSnapshot: log.sourceAnimeTitleSnapshot)
                        })
                })
        })
        try validate(backup)
        let encoder = JSONEncoder()
        return try encoder.encode(backup)
    }

    func decode(_ data: Data) throws -> PilgrimageBackup {
        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
        let backup = try decoder.decode(PilgrimageBackup.self, from: data)
        try validate(backup)
        return backup
    }

    struct RestoreResult {
        let added: Int
        let skipped: Int
    }

    func restore(_ backup: PilgrimageBackup, into container: ModelContainer) throws -> RestoreResult {
        try validate(backup)
        // This context owns only the import, so rollback never discards an editor's pending changes.
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let existingIDs = Set(try context.fetch(FetchDescriptor<PilgrimagePlan>()).map(\.id))
        let additions = backup.plans.filter { !existingIDs.contains($0.id) }
        let existingLogs = Set(try context.fetch(FetchDescriptor<VisitLog>()).map(\.id))
        guard !additions.contains(where: { $0.spots.contains { $0.logs.contains { existingLogs.contains($0.id) } } }) else {
            throw BackupError.conflictingLog
        }
        guard !additions.isEmpty else { return RestoreResult(added: 0, skipped: backup.plans.count) }
        do {
            for source in additions {
                let plan = PilgrimagePlan(animeTitle: source.animeTitle, destination: source.destination,
                    date: source.date, note: source.note, isCompleted: source.isCompleted, coverImageURL: source.coverImageURL)
                plan.id = source.id
                plan.hasStarted = source.hasStarted
                context.insert(plan)
                for item in source.spots {
                    let spot = PilgrimageSpot(name: item.name, address: item.address,
                        latitude: item.latitude, longitude: item.longitude, isFavorite: item.isFavorite,
                        isVisited: item.isVisited, imageURL: item.imageURL, anitabiBangumiID: item.anitabiBangumiID,
                        anitabiPointID: item.anitabiPointID, sourceAnimeTitle: item.sourceAnimeTitle)
                    spot.note = item.note
                    spot.photoData = item.photoData
                    spot.referencePhotoData = item.referencePhotoData
                    spot.anitabiOrigin = item.anitabiOrigin
                    spot.anitabiOriginURL = item.anitabiOriginURL
                    context.insert(spot)
                    plan.spots.append(spot)
                    for record in item.logs {
                        let log = VisitLog(date: record.date, notes: record.notes, spot: spot)
                        log.id = record.id
                        log.photoData = record.photoData
                        log.referencePhotoData = record.referencePhotoData
                        log.sourceAnimeTitleSnapshot = record.sourceAnimeTitleSnapshot
                        context.insert(log)
                        if !spot.visitLogs.contains(where: { $0 === log }) { spot.visitLogs.append(log) }
                    }
                }
            }
            try persist(context)
            return RestoreResult(added: additions.count, skipped: backup.plans.count - additions.count)
        } catch {
            context.rollback()
            throw error
        }
    }

    private func validate(_ backup: PilgrimageBackup) throws {
        guard backup.format == "SeichiTabi", backup.version == 1 else { throw BackupError.unsupportedFormat }
        var planIDs = Set<UUID>()
        var logIDs = Set<UUID>()
        guard backup.createdAt.timeIntervalSinceReferenceDate.isFinite else { throw BackupError.invalidContents }
        for plan in backup.plans {
            guard planIDs.insert(plan.id).inserted, plan.date.timeIntervalSinceReferenceDate.isFinite else { throw BackupError.invalidContents }
            for spot in plan.spots {
                // SQLite may normalize NaN on save. Reject it rather than silently relocating a spot.
                // Finite legacy out-of-range values are retained for correction in the editor.
                guard spot.latitude.isFinite, spot.longitude.isFinite else { throw BackupError.nonfiniteCoordinates }
                for log in spot.logs {
                    guard logIDs.insert(log.id).inserted, log.date.timeIntervalSinceReferenceDate.isFinite else { throw BackupError.invalidContents }
                }
            }
        }
    }
}
