import SwiftUI

struct GroupedRoutePreviewView: View {
    let model: GroupedRoutePreviewModel
    @State private var durationEditor: DurationEditor?
    @Environment(\.locale) private var locale

    private struct DurationEditor: Identifiable {
        let id: TransitRouting.Query
        let minutes: Int?
    }

    var body: some View {
        List {
            if let schedule = model.schedule {
                itinerary(schedule)
            }
            if let failure = model.failure {
                Section {
                    Label(failureTitle(failure), systemImage: "exclamationmark.triangle")
                    if failure == .generation {
                        Button("Try Again") {
                            model.retryFailedOperation()
                        }
                    }
                }
            }
            if model.isWorking {
                Section {
                    ProgressView(model.schedule == nil ? "Planning grouped route…" : "Updating transfer times…")
                    Button("Cancel", role: .cancel, action: model.cancel)
                }
            } else if model.schedule == nil && model.failure == nil {
                Button("Generate Preview", action: model.generate)
            }
        }
        .navigationTitle("Grouped Route Preview")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if model.schedule == nil && model.failure == nil { model.generate() }
        }
        .onDisappear(perform: model.cancel)
        .sheet(item: $durationEditor) { editor in
            GroupedTransferDurationView(minutes: editor.minutes) { minutes in
                model.setDuration(minutes, for: editor.id)
            }
        }
    }

    @ViewBuilder
    private func itinerary(_ schedule: TransitSchedulePipeline.Output) -> some View {
        let input = schedule.input
        let timeline = GroupedRoutePreview.Timeline(snapshot: model.snapshot, schedule: schedule)
        Section {
            LabeledContent("Trip Date", value: format(input.date(input.departure), date: true))
            LabeledContent("Time Zone", value: model.snapshot.timeZone.identifier)
            LabeledContent("Status") { Text(summary(schedule.evaluation.status)) }
            if input.spots.contains(where: { !$0.stop.isRequired }) {
                Text("Grouped preview keeps included optional stops.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let finish = schedule.evaluation.finish {
                LabeledContent("Estimated Finish", value: format(input.date(finish), date: true))
            }
            if !schedule.evaluation.issues.isEmpty {
                ForEach(Array(schedule.evaluation.issues.enumerated()), id: \.offset) { _, issue in
                    Text(issueDescription(issue))
                        .foregroundStyle(.secondary)
                }
            }
            if let missing = schedule.evaluation.segments.first(where: { $0.walking && $0.to == nil }) {
                let from = model.snapshot.locationsByID[missing.originID]?.name ?? ""
                let to = model.snapshot.locationsByID[missing.destinationID]?.name ?? ""
                Text("Walking time needed: \(from) → \(to)")
                    .foregroundStyle(.secondary)
                Button("Retry Walking Times", action: model.retryWalking)
                    .disabled(model.isWorking)
            }
        }
        ForEach(Array(timeline.stages.enumerated()), id: \.element.id) { index, stage in
            connection(stage.connection, input: input)
            Section("Walking Group \(index + 1)") {
                ForEach(stage.stops, id: \.id) { stop in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(stop.name)
                        if let visit = stage.visits.first(where: { $0.stopID == stop.id }) {
                            Text("\(format(input.date(visit.visitStart))) – \(format(input.date(visit.departure)))")
                                .foregroundStyle(.secondary)
                        } else {
                            Text("Visit Time Pending")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        connection(timeline.finish, input: input)
    }

    private func connection(_ connection: GroupedRoutePreview.Connection,
                            input: GlobalScheduleEvaluator.Input) -> some View {
        let segment = connection.segment
        let walking = segment?.walking ?? connection.walking
        let estimate = segment?.state?.estimate
        return Section {
            VStack(alignment: .leading, spacing: 5) {
                Label(walking ? "Walk" : "Transit", systemImage: walking ? "figure.walk" : "tram")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text("\(connection.origin.name) → \(connection.destination.name)")
                    .font(.headline)
            }
            LabeledContent("Departure", value: connection.departure(in: input).map { format($0, date: true) }
                           ?? String(localized: "Pending"))
            LabeledContent("Estimated Arrival", value: segment?.to.map { format(input.date($0), date: true) }
                           ?? String(localized: "Pending"))
            if let segment, let arrival = segment.to {
                let minutes = arrival - segment.from - segment.buffer
                LabeledContent("Duration") { Text("\(minutes) min") }
            }
            if connection.buffer > 0 {
                LabeledContent("Transfer Buffer") { Text("\(connection.buffer) min") }
            }
            Text(source(segment))
                .font(.subheadline)
                .foregroundStyle(.secondary)

            if connection.origin.coordinate != connection.destination.coordinate {
                mapLink(.apple, title: "Open in Apple Maps", connection: connection, walking: walking)
                mapLink(.google, title: "Open in Google Maps", connection: connection, walking: walking)
            }
            if let query = segment?.query {
                if segment?.to == nil {
                    Button("Retry Transit Estimate", action: model.retryTransit)
                        .disabled(model.isWorking)
                }
                Button(estimate?.source == .user ? "Edit Manual Duration" : "Enter Manual Duration") {
                    let minutes = estimate?.source == .user ? estimate.map { Int(ceil($0.travelSeconds / 60)) } : nil
                    durationEditor = .init(id: query, minutes: minutes)
                }
                .disabled(model.isWorking)
            }
        } header: {
            Text("Connection")
        }
    }

    @ViewBuilder
    private func mapLink(_ map: GroupedRoutePreview.Map, title: LocalizedStringKey,
                         connection: GroupedRoutePreview.Connection, walking: Bool) -> some View {
        if let url = map.url(from: connection.origin.coordinate, to: connection.destination.coordinate, walking: walking) {
            Link(destination: url) { Label(title, systemImage: "arrow.up.right") }
        }
    }

    private func format(_ dateValue: Date, date: Bool = false) -> String {
        Date.FormatStyle(date: date ? .abbreviated : .omitted, time: .shortened, locale: locale,
                         timeZone: model.snapshot.timeZone).format(dateValue)
    }

    private func source(_ segment: GlobalScheduleEvaluator.Segment?) -> LocalizedStringKey {
        guard let segment else { return "Pending Earlier Connection" }
        if segment.walking {
            switch segment.walkingState {
            case .known(let cost): return cost.seconds == 0 ? "Same Location" : "Valhalla Walking Estimate"
            case .unreachable: return "Walking Route Unavailable"
            default: return "Walking Estimate Missing"
            }
        }
        switch segment.state {
        case .known(let estimate):
            switch estimate.reliability {
            case .needsConfirmation: return "Manual Duration Needs Confirmation"
            case .unvalidated: return "MapKit Estimate · Unverified"
            case .unreliable: return "Transit Estimate Unreliable"
            case .simulated: return "Simulated Estimate"
            case .validated: return estimate.source == .user ? "Manual Duration" : "MapKit Transit Estimate"
            }
        case .temporaryFailure(.rateLimited): return "Transit Service Busy · Retry Later"
        case .temporaryFailure: return "Transit Estimate Failed"
        case .unavailable(.coverageUnverified): return "Transit Coverage Unverified"
        case .unavailable: return "Transit Estimate Unavailable"
        case .missing(.budgetExhausted): return "Transit Query Limit Reached"
        default: return "Transit Estimate Missing"
        }
    }

    private func issueDescription(_ issue: String) -> String {
        let parts = issue.components(separatedBy: ": ")
        let names = parts.dropFirst().first?.components(separatedBy: " → ").map {
            model.snapshot.locationsByID[$0]?.name ?? $0
        }.joined(separator: " → ") ?? ""
        switch parts.first {
        case "overall deadline": return String(localized: "The route exceeds the latest arrival time.")
        case "time window or deadline": return String(localized: "\(names) does not fit the visit window or deadline.")
        case "required spot omitted": return String(localized: "Required stop missing: \(names)")
        case "walking leg budget": return String(localized: "Walking limit exceeded: \(names)")
        case "cluster walking budget", "final cluster walking budget":
            return String(localized: "A walking group exceeds its walking limit.")
        case "walking unavailable": return String(localized: "Walking route unavailable: \(names)")
        case "transport unavailable": return String(localized: "Transit unavailable: \(names)")
        default: return String(localized: "Review the route constraints.")
        }
    }

    private func summary(_ status: GlobalScheduleEvaluator.Status) -> LocalizedStringKey {
        switch status {
        case .validated: "Checked"
        case .validatedWithManualCosts: "Checked with Manual Durations"
        case .partial: "Partially Checked"
        case .conflicts: "Constraints Conflict"
        case .simulated: "Simulated"
        }
    }

    private func failureTitle(_ failure: GroupedRoutePreviewModel.Failure) -> LocalizedStringKey {
        switch failure {
        case .localTime: "Choose a time that occurs once on this date in the trip time zone."
        case .dayLength: "Choose a planning window of 24 hours or less."
        case .duration: "Each stop must take 1 to 1,440 minutes."
        case .configuration: "Walking estimates aren't configured for this build."
        case .generation: "Couldn't update the grouped route. Please try again."
        }
    }
}

private struct GroupedTransferDurationView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    let apply: (Int) -> Void

    init(minutes: Int?, apply: @escaping (Int) -> Void) {
        _text = State(initialValue: minutes.map(String.init) ?? "")
        self.apply = apply
    }

    private var minutes: Int? {
        guard let number = Int(text.trimmingCharacters(in: .whitespaces)), (1...1440).contains(number) else { return nil }
        return number
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Duration in Minutes", text: $text)
                    .keyboardType(.numberPad)
                Text("Enter 1 to 1,440 minutes. The transfer buffer is already counted separately.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .navigationTitle("Manual Duration")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        if let minutes { apply(minutes); dismiss() }
                    }
                    .disabled(minutes == nil)
                }
            }
        }
    }
}
