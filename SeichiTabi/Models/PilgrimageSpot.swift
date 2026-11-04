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
    var latitude: Double
    var longitude: Double
    var isFavorite: Bool
    var isVisited: Bool
    var imageURL: String?
    @Relationship(deleteRule: .cascade, inverse: \VisitLog.spot)
    var visitLogs: [VisitLog]
    
    init(name: String, address: String, latitude: Double, longitude: Double, isFavorite: Bool = false, isVisited: Bool = false, imageURL: String? = nil) {
        self.name = name
        self.address = address
        self.latitude = latitude
        self.longitude = longitude
        self.isFavorite = isFavorite
        self.isVisited = isVisited
        self.imageURL = imageURL
        self.visitLogs = []
    }
}
