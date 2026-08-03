//
//  PreviewSampleData.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/7/7.
//

import SwiftUI
import SwiftData

@MainActor
class PreviewSampleData {
    // A completely isolated in-memory container that wipes out every time the preview restarts
    static let container: ModelContainer = {
        do {
            let config = ModelConfiguration(isStoredInMemoryOnly: true)
            let container = try ModelContainer(
                for: PilgrimagePlan.self,
                PilgrimageSpot.self,
                configurations: config
            )
            
            // ─── Injecting Dummy Cards for Debugging ───
            let context = container.mainContext
            
            let dummyspot1 = PilgrimageSpot(name: "丰岛区", address: "toshima", latitude: 100.00, longitude: 100.00, isFavorite: true, isVisited: true)
            let dummy1 = PilgrimagePlan(animeTitle: "BanG Dream! MyGO!!!!!", destination: "东京 · 丰岛区", date: Date().addingTimeInterval(86400 * 10), note: "note", isCompleted: false)
            let dummy2 = PilgrimagePlan(animeTitle: "Love Live! Sunshine!!", destination: "静冈 · 沼津内浦", date: Date().addingTimeInterval(-86400 * 5), note: "note", isCompleted: true)
            let dummy3 = PilgrimagePlan(animeTitle: "灌篮高手", destination: "神奈川 · 镰仓高校", date: Date().addingTimeInterval(-86400 * 100), note: "note", isCompleted: true)
            dummy1.spots.insert(dummyspot1, at: 0)
            
            context.insert(dummy1)
            context.insert(dummy2)
            context.insert(dummy3)
            
            return container
        } catch {
            fatalError("Failed to create preview container: \(error.localizedDescription)")
        }
    }()
}
