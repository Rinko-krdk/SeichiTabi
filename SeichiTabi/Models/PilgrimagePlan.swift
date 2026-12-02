//
//  PilgrimagePlan.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/6/11.
//

import Foundation
import SwiftData

// 2. Turn this class into a SwiftData Entity using @Model
@Model
class PilgrimagePlan {
    // SwiftData will automatically handle UUID generation if we don't specify,
    // but explicitly declaring it is a great practice.
    @Relationship(deleteRule: .cascade) // If a plan is deleted, its spots should be deleted too
    var spots: [PilgrimageSpot]
    var id: UUID
    var animeTitle: String
    var destination: String
    var date: Date // Using real Date object instead of String for powerful scheduling
    var note: String?
    var isCompleted: Bool // The powerhouse for SwiftData queries
    var hasStarted: Bool = false
    var coverImageURL: String?
    var routePlanningData: Data?

    func readRoutePlanningSettings() throws -> RoutePlanningSettings? {
        try routePlanningData.map { try JSONDecoder().decode(RoutePlanningSettings.self, from: $0) }
    }
    
    // 3. Elegant Mapping: Convert the backend Bool to your frontend PlanStatus tag
    var status: PlanStatus {
        get { isCompleted ? .completed : (hasStarted ? .ongoing : .pending) }
        set {
            isCompleted = newValue == .completed
            hasStarted = newValue != .pending
        }
    }
    
    // Designated initializer for SwiftData
    init(animeTitle: String, destination: String, date: Date, note: String? = nil, isCompleted: Bool = false, coverImageURL: String? = nil) {
        self.id = UUID()
        self.animeTitle = animeTitle
        self.destination = destination
        self.date = date
        self.isCompleted = isCompleted
        self.note = note
        self.spots = [] // Initialize an empty array for spots
        self.coverImageURL = coverImageURL
    }
}
