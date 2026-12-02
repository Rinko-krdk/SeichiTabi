//
//  PilgrimageSpot.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/7/13.
//

import Foundation
import SwiftData

@Model
final class PilgrimageSpot {
    var name: String
    var address: String
    var note: String? // Legacy storage, cleared by PilgrimageStore.
    var latitude: Double
    var longitude: Double
    var isFavorite: Bool
    var isVisited: Bool
    var imageURL: String?
    @Attribute(.externalStorage) var photoData: Data?
    @Attribute(.externalStorage) var referencePhotoData: Data? // Legacy storage.
    var anitabiBangumiID: Int?
    var anitabiPointID: String?
    var sourceAnimeTitle: String?
    var anitabiOrigin: String?
    var anitabiOriginURL: String?
    var routePlanningID: UUID?

    var anitabiSourceKey: AnitabiSourceKey? {
        guard let anitabiBangumiID, let anitabiPointID else { return nil }
        return AnitabiSourceKey(bangumiID: anitabiBangumiID, pointID: anitabiPointID)
    }

    @Relationship(deleteRule: .cascade, inverse: \VisitLog.spot)
    var visitLogs: [VisitLog]
    
    init(name: String, address: String, latitude: Double, longitude: Double, isFavorite: Bool = false, isVisited: Bool = false, imageURL: String? = nil, anitabiBangumiID: Int? = nil, anitabiPointID: String? = nil, sourceAnimeTitle: String? = nil) {
        self.name = name
        self.address = address
        self.latitude = latitude
        self.longitude = longitude
        self.isFavorite = isFavorite
        self.isVisited = isVisited
        self.imageURL = imageURL
        self.anitabiBangumiID = anitabiBangumiID
        self.anitabiPointID = anitabiPointID
        self.sourceAnimeTitle = sourceAnimeTitle
        self.visitLogs = []
    }
}
