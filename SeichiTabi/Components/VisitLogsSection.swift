import SwiftData
import SwiftUI

struct VisitLogsSection: View {
    let place: SavedPlace
    @Environment(\.modelContext) private var modelContext
    @State private var errorMessage: String?

    private var sortedLogs: [VisitLog] {
        place.visitLogs.sorted {
            if $0.date != $1.date { return $0.date > $1.date }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    var body: some View {
        Section("Check In") {
            VisitCheckInControl(
                coordinate: SpotCoordinate(latitude: place.latitude, longitude: place.longitude),
                visits: place.visitLogs
            ) { location, now in
                try SavedPlaceService().checkIn(to: place, location: location, at: now, in: modelContext)
            }
        }

        Section("Visit History") {
            if sortedLogs.isEmpty {
                Text("No visits yet").foregroundStyle(.secondary)
            } else {
                ForEach(sortedLogs, id: \.id) { log in
                    Text(log.date, format: .dateTime.year().month().day().hour().minute())
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button("Delete Visit", systemImage: "trash", role: .destructive) {
                                delete(log)
                            }
                        }
                }
            }
        }
        .alert("Couldn't Update Visits", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "Please try again.")
        }
    }

    private func delete(_ log: VisitLog) {
        do {
            try SavedPlaceService().deleteVisit(log, in: modelContext)
        } catch {
            errorMessage = "The visit couldn't be deleted. Please try again.\n\(error.localizedDescription)"
        }
    }
}
