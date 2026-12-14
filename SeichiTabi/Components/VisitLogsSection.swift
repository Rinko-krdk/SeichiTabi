import SwiftUI
import SwiftData

struct VisitLogsSection: View {
    let place: SavedPlace
    @Environment(\.modelContext) private var modelContext
    @State private var visitDate = Date()
    @State private var errorMessage: String?

    private var sortedLogs: [VisitLog] {
        place.visitLogs.sorted {
            if $0.date != $1.date { return $0.date > $1.date }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    var body: some View {
        Section("Visits") {
            if sortedLogs.isEmpty {
                Text("Not visited yet")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(sortedLogs, id: \.id) { log in
                    Text(log.date, format: .dateTime.year().month().day())
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button("Delete Visit", systemImage: "trash", role: .destructive) {
                                delete(log)
                            }
                        }
                }
            }
            DatePicker("Visit date", selection: $visitDate, in: ...Date(), displayedComponents: .date)
            Button("Add Visit", systemImage: "checkmark.circle") {
                addVisit()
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

    private func addVisit() {
        do {
            try SavedPlaceService().addVisit(
                to: place,
                date: Calendar.current.startOfDay(for: visitDate),
                in: modelContext
            )
        } catch {
            errorMessage = "The visit couldn't be saved. Please try again.\n\(error.localizedDescription)"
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
