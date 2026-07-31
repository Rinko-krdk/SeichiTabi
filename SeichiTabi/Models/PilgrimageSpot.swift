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
    var animeWork: AnimeWork?
    
    init(name: String, address: String, latitude: Double, longitude: Double, isFavorite: Bool, isVisited: Bool, animeWork: AnimeWork? = nil) {
        self.name = name
        self.address = address
        self.latitude = latitude
        self.longitude = longitude
        self.isFavorite = isFavorite
        self.isVisited = isVisited
        self.animeWork = animeWork
    }
}
