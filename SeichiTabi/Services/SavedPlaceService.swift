import CoreLocation
import Foundation
import SwiftData

struct PlaceDraft {
    var name: String
    var address: String
    var coordinate: SpotCoordinate
    var note: String
    var isFavorite: Bool
    var photoData: Data?
}

enum PlaceEdit {
    case name(String)
    case coordinate(SpotCoordinate)
    case favorite(Bool)
    case photo(Data?)
}

enum SavedPlaceError: LocalizedError, Equatable {
    case invalidFields
    case unavailable

    var errorDescription: String? {
        switch self {
        case .invalidFields: return "Enter a name and valid latitude (−90…90) and longitude (−180…180)."
        case .unavailable: return "This place is no longer available. Close the screen and try again."
        }
    }
}

nonisolated struct AtlasPlaceSnapshot: Sendable {
    var imageURL: URL?
    var origin: String?
    var originURL: URL?
}

@MainActor
struct SavedPlaceService {
    private let persist: (ModelContext) throws -> Void
    private let fetchPlaces: (ModelContext) throws -> [SavedPlace]

    init(persist: @escaping (ModelContext) throws -> Void = { try $0.save() },
         fetchPlaces: @escaping (ModelContext) throws -> [SavedPlace] = {
             try $0.fetch(FetchDescriptor<SavedPlace>())
         }) {
        self.persist = persist
        self.fetchPlaces = fetchPlaces
    }

    func place(for key: AnitabiSourceKey, in context: ModelContext) throws -> SavedPlace? {
        try fetchPlaces(context).first { $0.atlasKey == key }
    }

    @discardableResult
    func savedPlace(for point: AtlasPoint, title: String, workTitle: String?,
                    snapshot: AtlasPlaceSnapshot = .init(), in context: ModelContext) throws -> SavedPlace {
        if let existing = try place(for: point.id, in: context) {
            let previous = (existing.sourceAnimeTitle, existing.imageURL,
                            existing.anitabiOrigin, existing.anitabiOriginURL)
            if existing.sourceAnimeTitle == nil, let workTitle, !workTitle.isEmpty {
                existing.sourceAnimeTitle = workTitle
            }
            if existing.imageURL == nil { existing.imageURL = snapshot.imageURL?.absoluteString }
            if existing.anitabiOrigin == nil { existing.anitabiOrigin = snapshot.origin }
            if existing.anitabiOriginURL == nil { existing.anitabiOriginURL = snapshot.originURL?.absoluteString }
            if previous.0 != existing.sourceAnimeTitle || previous.1 != existing.imageURL
                || previous.2 != existing.anitabiOrigin || previous.3 != existing.anitabiOriginURL {
                do {
                    try persist(context)
                } catch {
                    (existing.sourceAnimeTitle, existing.imageURL,
                     existing.anitabiOrigin, existing.anitabiOriginURL) = previous
                    throw error
                }
            }
            return existing
        }
        guard point.coordinate.isValid else { throw SavedPlaceError.invalidFields }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let place = SavedPlace(
            name: name.isEmpty ? String(localized: "Saved Place") : name,
            latitude: point.coordinate.latitude,
            longitude: point.coordinate.longitude,
            imageURL: snapshot.imageURL?.absoluteString,
            anitabiBangumiID: point.id.bangumiID,
            anitabiPointID: point.id.pointID,
            sourceAnimeTitle: workTitle,
            anitabiOrigin: snapshot.origin,
            anitabiOriginURL: snapshot.originURL?.absoluteString
        )
        context.insert(place)
        do {
            try persist(context)
        } catch {
            context.delete(place)
            throw error
        }
        return place
    }

    @discardableResult
    func toggleFavorite(for point: AtlasPoint, title: String, workTitle: String?,
                        snapshot: AtlasPlaceSnapshot = .init(), in context: ModelContext) throws -> SavedPlace {
        let place = try savedPlace(for: point, title: title, workTitle: workTitle,
                                   snapshot: snapshot, in: context)
        place.isFavorite.toggle()
        do {
            try persist(context)
        } catch {
            place.isFavorite.toggle()
            throw error
        }
        return place
    }

    func setFavorite(_ isFavorite: Bool, for place: SavedPlace, in context: ModelContext) throws {
        try saveField(on: place, at: \.isFavorite, value: isFavorite, in: context, persist: persist)
    }

    @discardableResult
    func checkIn(for point: AtlasPoint, title: String, workTitle: String?,
                 snapshot: AtlasPlaceSnapshot = .init(), location: CLLocation,
                 at now: Date = .now, timeZone: TimeZone = .current,
                 in context: ModelContext) throws -> SavedPlace {
        let existing = try place(for: point.id, in: context)
        let coordinate = existing.map { SpotCoordinate(latitude: $0.latitude, longitude: $0.longitude) }
            ?? point.coordinate
        _ = try VisitCheckInPolicy.validate(to: coordinate, from: location, at: now)
        let place = try savedPlace(for: point, title: title, workTitle: workTitle,
                                   snapshot: snapshot, in: context)
        _ = try checkIn(to: place, location: location, at: now, timeZone: timeZone, in: context)
        return place
    }

    @discardableResult
    func create(_ draft: PlaceDraft, in context: ModelContext) throws -> SavedPlace {
        try create(draft, addingTo: nil, in: context)
    }

    @discardableResult
    func create(_ draft: PlaceDraft, addingTo guide: Guide?, in context: ModelContext) throws -> SavedPlace {
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, draft.coordinate.isValid else { throw SavedPlaceError.invalidFields }
        let place = SavedPlace(
            name: name,
            address: draft.address,
            latitude: draft.coordinate.latitude,
            longitude: draft.coordinate.longitude,
            note: draft.note.isEmpty ? nil : draft.note,
            isFavorite: draft.isFavorite
        )
        place.photoData = draft.photoData
        context.insert(place)

        var entry: GuidePlace?
        if let guide {
            let position = (guide.entries.map(\.position).max() ?? -1) + 1
            let created = GuidePlace(guide: guide, place: place, position: position)
            context.insert(created)
            if !guide.entries.contains(where: { $0 === created }) { guide.entries.append(created) }
            if !place.guideEntries.contains(where: { $0 === created }) { place.guideEntries.append(created) }
            entry = created
        }

        do {
            try persist(context)
        } catch {
            if let entry {
                guide?.entries.removeAll { $0 === entry }
                place.guideEntries.removeAll { $0 === entry }
                context.delete(entry)
            }
            context.delete(place)
            throw error
        }
        return place
    }

    func update(_ place: SavedPlace, change: PlaceEdit, in context: ModelContext) throws {
        guard place.modelContext === context, !place.isDeleted else { throw SavedPlaceError.unavailable }
        switch change {
        case .name(let name):
            let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty else { throw SavedPlaceError.invalidFields }
            try saveField(on: place, at: \.name, value: value, in: context, persist: persist)
        case .coordinate(let coordinate):
            guard coordinate.isValid else { throw SavedPlaceError.invalidFields }
            let original = SpotCoordinate(latitude: place.latitude, longitude: place.longitude)
            guard coordinate != original else { return }
            (place.latitude, place.longitude) = (coordinate.latitude, coordinate.longitude)
            do {
                try persist(context)
            } catch {
                (place.latitude, place.longitude) = (original.latitude, original.longitude)
                throw error
            }
        case .favorite(let isFavorite):
            try saveField(on: place, at: \.isFavorite, value: isFavorite, in: context, persist: persist)
        case .photo(let data):
            try saveField(on: place, at: \.photoData, value: data, in: context, persist: persist)
        }
    }

    @discardableResult
    func checkIn(to place: SavedPlace, location: CLLocation, at now: Date = .now,
                 timeZone: TimeZone = .current, in context: ModelContext) throws -> VisitLog {
        guard place.modelContext === context, !place.isDeleted,
              now.timeIntervalSinceReferenceDate.isFinite else { throw SavedPlaceError.unavailable }
        _ = try VisitCheckInPolicy.validate(
            to: SpotCoordinate(latitude: place.latitude, longitude: place.longitude),
            from: location, at: now
        )
        // Fetch in the write layer as well as reading the observed relationship: a stale UI
        // or two quick taps must not create two records for the same local date.
        let stored = try context.fetch(FetchDescriptor<VisitLog>()).filter { $0.place.id == place.id }
        guard !VisitCheckInPolicy.visitedToday(stored + place.visitLogs, at: now, timeZone: timeZone) else {
            throw VisitCheckInError.visitedToday
        }
        let log = VisitLog(date: now, place: place,
                           localDayID: VisitCheckInPolicy.localDayID(for: now, timeZone: timeZone))
        context.insert(log)
        if !place.visitLogs.contains(where: { $0 === log }) { place.visitLogs.append(log) }
        do {
            try persist(context)
        } catch {
            place.visitLogs.removeAll { $0 === log }
            context.delete(log)
            throw error
        }
        return log
    }

    func deleteVisit(_ log: VisitLog, in context: ModelContext) throws {
        let place = log.place
        place.visitLogs.removeAll { $0 === log }
        context.delete(log)
        do {
            try persist(context)
        } catch {
            context.insert(log)
            place.visitLogs.append(log)
            throw error
        }
    }

    /// Deletes the place in the shared context so open guide/list views update immediately.
    /// Pending valid edits are saved first; a failed delete is rolled back.
    func delete(_ place: SavedPlace, in context: ModelContext) throws {
        guard place.modelContext === context, !place.isDeleted else { throw SavedPlaceError.unavailable }
        try context.save()
        context.delete(place)
        do {
            try persist(context)
        } catch {
            context.rollback()
            throw error
        }
    }
}
