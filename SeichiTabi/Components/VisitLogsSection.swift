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
        Section("Visit Logs") {
            if sortedLogs.isEmpty {
                Text("No visit logs yet")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(sortedLogs, id: \.id) { log in
                    VisitLogRow(log: log)
                }
            }
        }
    }
}

private struct VisitLogRow: View {
    let log: VisitLog

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(log.date, format: .dateTime.year().month().day())
                .font(.headline)

            if let notes = log.notes,
               !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(verbatim: notes)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("No notes")
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}
