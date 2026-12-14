import Foundation
import SwiftData

@Model
final class Guide {
    var id: UUID
    var name: String
    var note: String?
    var createdAt: Date

    @Relationship(deleteRule: .cascade, inverse: \GuidePlace.guide)
    var entries: [GuidePlace]

    init(name: String, note: String? = nil, createdAt: Date = .now) {
        self.id = UUID()
        self.name = name
        self.note = note
        self.createdAt = createdAt
        self.entries = []
    }

    var orderedPlaces: [SavedPlace] {
        entries.sorted { $0.position < $1.position }.map(\.place)
    }
}
