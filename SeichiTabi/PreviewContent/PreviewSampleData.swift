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
    static func makeVisitLogSample(hasLogs: Bool) -> (container: ModelContainer, spot: PilgrimageSpot) {
        do {
            let container = try ModelContainer(
                for: PilgrimagePlan.self, PilgrimageSpot.self, VisitLog.self,
                configurations: ModelConfiguration(isStoredInMemoryOnly: true)
            )
            let spot = PilgrimageSpot(
                name: "池袋站", address: "Tokyo · Toshima",
                latitude: 35.7295, longitude: 139.7109, isVisited: true
            )
            let context = container.mainContext
            context.insert(spot)
            if hasLogs {
                let date = Date(timeIntervalSince1970: 1_780_000_000)
                let logs = [
                    VisitLog(date: date.addingTimeInterval(-86400), notes: "An earlier visit.", spot: spot),
                    VisitLog(date: date, notes: "Returned to the station after walking through the neighborhood.\n\nThe evening light matched the scene beautifully. We stopped to compare the reference and wrote down the details to remember for another trip.", spot: spot),
                    VisitLog(date: date, notes: nil, spot: spot),
                    VisitLog(date: date.addingTimeInterval(-172800), notes: " \n ", spot: spot),
                    VisitLog(date: date.addingTimeInterval(-259200), notes: "", spot: spot)
                ]
                for log in logs {
                    context.insert(log)
                    if !spot.visitLogs.contains(where: { $0 === log }) {
                        spot.visitLogs.append(log)
                    }
                }
            }
            try context.save()
            return (container, spot)
        } catch {
            fatalError("Failed to create visit log preview: \(error.localizedDescription)")
        }
    }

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
            
            let dummyspot1 = PilgrimageSpot(name: "丰岛区", address: "toshima", latitude: 35.7295, longitude: 139.7109, isFavorite: true, isVisited: true)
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
