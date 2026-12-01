//
//  VisitLog.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/09/05.
//

import Foundation
import SwiftData

@Model
final class VisitLog {
    var id: UUID
    var date: Date
    // Legacy storage. Store cleanup deletes every pre-upgrade visit; check-in writes only the date.
    var notes: String?
    var spot: PilgrimageSpot
    @Attribute(.externalStorage) var photoData: Data?
    @Attribute(.externalStorage) var referencePhotoData: Data?
    var sourceAnimeTitleSnapshot: String?

    init(date: Date, notes: String? = nil, spot: PilgrimageSpot) {
        self.id = UUID()
        self.date = date
        self.notes = notes
        self.spot = spot
    }
}
