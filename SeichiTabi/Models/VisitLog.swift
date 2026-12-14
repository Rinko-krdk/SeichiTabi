import Foundation
import SwiftData

@Model
final class VisitLog {
    var id: UUID
    var date: Date
    var place: SavedPlace

    init(date: Date, place: SavedPlace) {
        self.id = UUID()
        self.date = date
        self.place = place
    }
}
