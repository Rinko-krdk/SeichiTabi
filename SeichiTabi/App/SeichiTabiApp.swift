//
//  SeichiTabiApp.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/6/9.
//

import SwiftUI
import SwiftData

@main
struct SeichiTabiApp: App {
    var sharedModelContainer: ModelContainer = {
        let schema = Schema([
            PilgrimagePlan.self,
            PilgrimageSpot.self,
            VisitLog.self,
        ])
        let modelConfiguration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        

        do {
            return try ModelContainer(for: schema, configurations: [modelConfiguration])
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }()

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(sharedModelContainer)
    }
}

