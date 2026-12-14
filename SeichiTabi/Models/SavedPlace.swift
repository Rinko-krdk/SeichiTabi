import Foundation
import SwiftData

@Model
final class SavedPlace {
    var id: UUID
    var name: String
    var address: String
    var latitude: Double
    var longitude: Double
    var note: String?
    var createdAt: Date
    var isFavorite: Bool

    var imageURL: String?
    @Attribute(.externalStorage) var photoData: Data?

    // Snapshot of the Atlas identity and information needed when the catalogue is offline.
    var anitabiBangumiID: Int?
    var anitabiPointID: String?
    var sourceAnimeTitle: String?
    var anitabiOrigin: String?
    var anitabiOriginURL: String?

    @Relationship(deleteRule: .cascade, inverse: \VisitLog.place)
    var visitLogs: [VisitLog]

    @Relationship(deleteRule: .cascade, inverse: \GuidePlace.place)
    var guideEntries: [GuidePlace]

    init(
        name: String,
        address: String = "",
        latitude: Double,
        longitude: Double,
        note: String? = nil,
        isFavorite: Bool = false,
        imageURL: String? = nil,
        anitabiBangumiID: Int? = nil,
        anitabiPointID: String? = nil,
        sourceAnimeTitle: String? = nil,
        anitabiOrigin: String? = nil,
        anitabiOriginURL: String? = nil,
        createdAt: Date = .now
    ) {
        self.id = UUID()
        self.name = name
        self.address = address
        self.latitude = latitude
        self.longitude = longitude
        self.note = note
        self.isFavorite = isFavorite
        self.imageURL = imageURL
        self.anitabiBangumiID = anitabiBangumiID
        self.anitabiPointID = anitabiPointID
        self.sourceAnimeTitle = sourceAnimeTitle
        self.anitabiOrigin = anitabiOrigin
        self.anitabiOriginURL = anitabiOriginURL
        self.createdAt = createdAt
        self.visitLogs = []
        self.guideEntries = []
    }

    var atlasKey: AnitabiSourceKey? {
        guard let anitabiBangumiID, let anitabiPointID else { return nil }
        return AnitabiSourceKey(bangumiID: anitabiBangumiID, pointID: anitabiPointID)
    }

    var isVisited: Bool { !visitLogs.isEmpty }
    var isCustom: Bool { atlasKey == nil }
}
