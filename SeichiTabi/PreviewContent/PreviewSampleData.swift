import SwiftUI
import SwiftData

@MainActor
enum PreviewSampleData {
    static let container: ModelContainer = {
        do {
            let container = try ModelContainer(
                for: Guide.self, GuidePlace.self, SavedPlace.self, VisitLog.self,
                configurations: ModelConfiguration(isStoredInMemoryOnly: true)
            )
            let context = container.mainContext
            let station = SavedPlace(
                name: "池袋站", address: "Tokyo · Toshima",
                latitude: 35.7295, longitude: 139.7109,
                isFavorite: true,
                anitabiBangumiID: 22759, anitabiPointID: "sample", sourceAnimeTitle: "花咲くいろは"
            )
            let school = SavedPlace(
                name: "学校前", address: "Toyama",
                latitude: 36.7, longitude: 137.2,
                sourceAnimeTitle: "花咲くいろは"
            )
            context.insert(station)
            context.insert(school)
            context.insert(VisitLog(date: .now, place: station))

            let guide = Guide(name: "花咲くいろは", note: "Weekend walk")
            context.insert(guide)
            for (index, place) in [station, school].enumerated() {
                let entry = GuidePlace(guide: guide, place: place, position: index)
                context.insert(entry)
                guide.entries.append(entry)
                place.guideEntries.append(entry)
            }
            try context.save()
            return container
        } catch {
            fatalError("Failed to create preview container: \(error.localizedDescription)")
        }
    }()
}
