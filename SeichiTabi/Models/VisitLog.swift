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
    var notes: String?
    var rating: Int?
    var spot: PilgrimageSpot

    init(date: Date, notes: String? = nil, rating: Int? = nil, spot: PilgrimageSpot) {
        self.id = UUID()
        self.date = date
        self.notes = notes
        self.rating = rating
        self.spot = spot
    }
}
