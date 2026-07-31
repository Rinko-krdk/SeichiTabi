//
//  AnimeWork.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/07/29.
//

import Foundation
import SwiftData

@Model
final class AnimeWork {
    var title: String
    var spots: [PilgrimageSpot]
    
    init(title: String, spots: [PilgrimageSpot]) {
        self.title = title
        self.spots = spots
    }
}

