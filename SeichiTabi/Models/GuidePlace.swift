import Foundation
import SwiftData

@Model
final class GuidePlace {
    var id: UUID
    var position: Int
    var addedAt: Date
    var guide: Guide
    var place: SavedPlace

    init(guide: Guide, place: SavedPlace, position: Int, addedAt: Date = .now) {
        self.id = UUID()
        self.guide = guide
        self.place = place
        self.position = position
        self.addedAt = addedAt
    }
}
