import Foundation
import SwiftData

struct SeichiTabiBackup: Codable {
    static let currentVersion = 1
    static let formatName = "SeichiTabiLibrary"

    var format = Self.formatName
    var version = Self.currentVersion
    var createdAt = Date()
    var guides: [GuideRecord]
    var places: [PlaceRecord]
    var visits: [VisitRecord]

    struct GuideRecord: Codable {
        var id: UUID
        var name: String
        var note: String?
        var createdAt: Date
        var entries: [EntryRecord]
    }

    struct EntryRecord: Codable {
        var placeID: UUID
        var position: Int
        var addedAt: Date
    }

    struct PlaceRecord: Codable {
        var id: UUID
        var name: String
        var address: String
        var latitude: Double
        var longitude: Double
        var note: String?
        var createdAt: Date
        var isFavorite: Bool
        var imageURL: String?
        var photoData: Data?
        var anitabiBangumiID: Int?
        var anitabiPointID: String?
        var sourceAnimeTitle: String?
        var anitabiOrigin: String?
        var anitabiOriginURL: String?
    }

    struct VisitRecord: Codable {
        var id: UUID
        var date: Date
        var placeID: UUID
        var localDayID: String?

        init(id: UUID, date: Date, placeID: UUID, localDayID: String? = nil) {
            self.id = id
            self.date = date
            self.placeID = placeID
            self.localDayID = localDayID
        }
    }

    var placeCount: Int { places.count }
    var visitCount: Int { visits.count }
}

enum BackupError: LocalizedError {
    case unsupportedFormat
    case invalidContents
    case conflictingIDs
    case conflictingVisit
    case nonfiniteCoordinates

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat: "This isn't a supported SeichiTabi library backup."
        case .invalidContents: "The backup contains duplicate IDs or invalid references. No data was restored."
        case .conflictingIDs: "The backup conflicts with a place or guide already on this device. No data was restored."
        case .conflictingVisit: "A visit record conflicts with a place already on this device. No data was restored."
        case .nonfiniteCoordinates: "A place contains an invalid coordinate. No data was changed."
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
        let guides = try context.fetch(FetchDescriptor<Guide>(sortBy: [SortDescriptor(\.name)]))
        let places = try context.fetch(FetchDescriptor<SavedPlace>(sortBy: [SortDescriptor(\.name)]))
        let visits = try context.fetch(FetchDescriptor<VisitLog>(sortBy: [SortDescriptor(\.date)]))

        let backup = SeichiTabiBackup(
            guides: guides.map { guide in
                SeichiTabiBackup.GuideRecord(
                    id: guide.id,
                    name: guide.name,
                    note: guide.note,
                    createdAt: guide.createdAt,
                    entries: guide.entries.sorted { $0.position < $1.position }.map {
                        .init(placeID: $0.place.id, position: $0.position, addedAt: $0.addedAt)
                    }
                )
            },
            places: places.map { place in
                SeichiTabiBackup.PlaceRecord(
                    id: place.id,
                    name: place.name,
                    address: place.address,
                    latitude: place.latitude,
                    longitude: place.longitude,
                    note: place.note,
                    createdAt: place.createdAt,
                    isFavorite: place.isFavorite,
                    imageURL: place.imageURL,
                    photoData: place.photoData,
                    anitabiBangumiID: place.anitabiBangumiID,
                    anitabiPointID: place.anitabiPointID,
                    sourceAnimeTitle: place.sourceAnimeTitle,
                    anitabiOrigin: place.anitabiOrigin,
                    anitabiOriginURL: place.anitabiOriginURL
                )
            },
            visits: visits.map { visit in
                .init(id: visit.id, date: visit.date, placeID: visit.place.id,
                      localDayID: visit.localDayID)
            }
        )
        try validate(backup)
        return try JSONEncoder().encode(backup)
    }

    func decode(_ data: Data) throws -> SeichiTabiBackup {
        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(
            positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN"
        )
        let backup = try decoder.decode(SeichiTabiBackup.self, from: data)
        try validate(backup)
        return backup
    }

    struct RestoreResult {
        let addedGuides: Int
        let skippedGuides: Int
        let addedPlaces: Int
    }

    func restore(_ backup: SeichiTabiBackup, into container: ModelContainer) throws -> RestoreResult {
        try validate(backup)
        let context = ModelContext(container)
        context.autosaveEnabled = false

        let existingPlaces = try context.fetch(FetchDescriptor<SavedPlace>())
        var placesByID = Dictionary(uniqueKeysWithValues: existingPlaces.map { ($0.id, $0) })
        var placesByKey: [AnitabiSourceKey: SavedPlace] = [:]
        for place in existingPlaces {
            if let key = place.atlasKey, placesByKey[key] == nil { placesByKey[key] = place }
        }
        let existingVisits = try context.fetch(FetchDescriptor<VisitLog>())
        var visitsByID = Dictionary(uniqueKeysWithValues: existingVisits.map { ($0.id, $0) })
        let existingGuideIDs = Set(try context.fetch(FetchDescriptor<Guide>()).map(\.id))

        var addedPlaces = 0
        for record in backup.places {
            if let existing = placesByID[record.id] {
                if existing.atlasKey != Self.key(bangumiID: record.anitabiBangumiID, pointID: record.anitabiPointID) {
                    throw BackupError.conflictingIDs
                }
                continue
            }
            if let key = Self.key(bangumiID: record.anitabiBangumiID, pointID: record.anitabiPointID),
               let existing = placesByKey[key] {
                placesByID[record.id] = existing
                continue
            }
            let place = SavedPlace(
                name: record.name,
                address: record.address,
                latitude: record.latitude,
                longitude: record.longitude,
                note: record.note,
                isFavorite: record.isFavorite,
                imageURL: record.imageURL,
                anitabiBangumiID: record.anitabiBangumiID,
                anitabiPointID: record.anitabiPointID,
                sourceAnimeTitle: record.sourceAnimeTitle,
                anitabiOrigin: record.anitabiOrigin,
                anitabiOriginURL: record.anitabiOriginURL,
                createdAt: record.createdAt
            )
            place.id = record.id
            place.photoData = record.photoData
            context.insert(place)
            placesByID[record.id] = place
            if let key = place.atlasKey, placesByKey[key] == nil { placesByKey[key] = place }
            addedPlaces += 1
        }

        for record in backup.visits {
            guard let place = placesByID[record.placeID] else { throw BackupError.invalidContents }
            if let existing = visitsByID[record.id] {
                if existing.place.id != place.id { throw BackupError.conflictingVisit }
                continue
            }
            let visit = VisitLog(date: record.date, place: place, localDayID: record.localDayID)
            visit.id = record.id
            context.insert(visit)
            if !place.visitLogs.contains(where: { $0 === visit }) { place.visitLogs.append(visit) }
            visitsByID[visit.id] = visit
        }

        var addedGuides = 0
        var skippedGuides = 0
        for record in backup.guides {
            guard !existingGuideIDs.contains(record.id) else {
                skippedGuides += 1
                continue
            }
            let guide = Guide(name: record.name, note: record.note, createdAt: record.createdAt)
            guide.id = record.id
            context.insert(guide)
            for entryRecord in record.entries.sorted(by: { $0.position < $1.position }) {
                guard let place = placesByID[entryRecord.placeID] else { throw BackupError.invalidContents }
                let entry = GuidePlace(guide: guide, place: place, position: entryRecord.position,
                                       addedAt: entryRecord.addedAt)
                context.insert(entry)
                if !guide.entries.contains(where: { $0 === entry }) { guide.entries.append(entry) }
                if !place.guideEntries.contains(where: { $0 === entry }) { place.guideEntries.append(entry) }
            }
            addedGuides += 1
        }

        do {
            try persist(context)
        } catch {
            context.rollback()
            throw error
        }
        return RestoreResult(addedGuides: addedGuides, skippedGuides: skippedGuides, addedPlaces: addedPlaces)
    }

    private func validate(_ backup: SeichiTabiBackup) throws {
        guard backup.format == SeichiTabiBackup.formatName, backup.version == SeichiTabiBackup.currentVersion,
              backup.createdAt.timeIntervalSinceReferenceDate.isFinite else {
            throw BackupError.unsupportedFormat
        }
        var placeIDs = Set<UUID>()
        var sourceKeys = Set<AnitabiSourceKey>()
        for place in backup.places {
            guard placeIDs.insert(place.id).inserted,
                  place.latitude.isFinite, place.longitude.isFinite,
                  place.createdAt.timeIntervalSinceReferenceDate.isFinite else {
                throw place.latitude.isFinite && place.longitude.isFinite
                    ? BackupError.invalidContents : BackupError.nonfiniteCoordinates
            }
            if let key = Self.key(bangumiID: place.anitabiBangumiID, pointID: place.anitabiPointID),
               !sourceKeys.insert(key).inserted {
                throw BackupError.invalidContents
            }
        }
        var visitIDs = Set<UUID>()
        for visit in backup.visits {
            guard visitIDs.insert(visit.id).inserted,
                  placeIDs.contains(visit.placeID),
                  visit.date.timeIntervalSinceReferenceDate.isFinite,
                  visit.localDayID.map(VisitCheckInPolicy.isValidDayID) ?? true else {
                throw BackupError.invalidContents
            }
        }
        var guideIDs = Set<UUID>()
        for guide in backup.guides {
            guard guideIDs.insert(guide.id).inserted,
                  guide.createdAt.timeIntervalSinceReferenceDate.isFinite else {
                throw BackupError.invalidContents
            }
            var entryPlaces = Set<UUID>()
            for entry in guide.entries {
                guard placeIDs.contains(entry.placeID), entryPlaces.insert(entry.placeID).inserted,
                      entry.addedAt.timeIntervalSinceReferenceDate.isFinite else {
                    throw BackupError.invalidContents
                }
            }
        }
    }

    private static func key(bangumiID: Int?, pointID: String?) -> AnitabiSourceKey? {
        guard let bangumiID, let pointID else { return nil }
        return AnitabiSourceKey(bangumiID: bangumiID, pointID: pointID)
    }
}
