import Foundation
import SwiftData

@Model
final class VisitLog {
    var id: UUID
    var date: Date
    /// Stable local calendar date for verified check-ins. Historical visits have no value.
    var localDayID: String?
    var place: SavedPlace

    init(date: Date, place: SavedPlace, localDayID: String? = nil) {
        self.id = UUID()
        self.date = date
        self.localDayID = localDayID
        self.place = place
    }
}
