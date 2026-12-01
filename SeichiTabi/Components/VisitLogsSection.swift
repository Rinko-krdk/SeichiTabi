import SwiftUI

struct VisitLogsSection: View {
    let spot: PilgrimageSpot

    private var sortedLogs: [VisitLog] {
        spot.visitLogs.sorted {
            if $0.date != $1.date { return $0.date > $1.date }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    var body: some View {
        Section("Check-ins") {
            if sortedLogs.isEmpty {
                Text("No check-ins yet")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(sortedLogs, id: \.id) { log in
                    Text(log.date, format: .dateTime.year().month().day())
                }
            }
        }
    }
}
