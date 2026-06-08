//
//  Item.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/6/9.
//

import Foundation
import SwiftData

@Model
final class Item {
    var timestamp: Date
    
    init(timestamp: Date) {
        self.timestamp = timestamp
    }
}
