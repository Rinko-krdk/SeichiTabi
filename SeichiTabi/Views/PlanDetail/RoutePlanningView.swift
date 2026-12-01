import SwiftUI
import UIKit

struct RoutePlanningView: View {
    @State private var draft: RoutePlanningDraft

    init(plan: PilgrimagePlan) {
        let candidates = plan.spots.map { spot in
            RoutePlanningDraft.Candidate(
                name: spot.name,
                coordinate: SpotCoordinate(latitude: spot.latitude, longitude: spot.longitude)
            )
        }
        _draft = State(initialValue: RoutePlanningDraft(tripDate: plan.date, candidates: candidates))
    }

    var body: some View {
        Form {
            Section("Trip Time") {
                LabeledContent("Trip Date") {
                    Text(draft.tripDate, format: Date.FormatStyle(
                        date: .abbreviated, time: .omitted, timeZone: draft.dateDisplayTimeZone
                    ))
                }
                NavigationLink {
                    RouteTimeZonePicker(selection: $draft.timeZone, deviceTimeZone: draft.dateDisplayTimeZone)
                } label: {
                    LabeledContent("Time Zone", value: timeZoneName(draft.timeZone.identifier))
                }
                RouteTimeField(title: "Departure", minute: $draft.hours.opensAt, suggestedMinute: 9 * 60)
                RouteTimeField(title: "Latest Arrival", minute: $draft.hours.closesAt, suggestedMinute: 18 * 60)
                if draft.hours.hasInvalidOrder {
                    RouteFieldError("Latest arrival must be after departure on the same day.")
                }
            }

            Section("Start & Finish") {
                NavigationLink {
                    RouteEndpointEditor(title: "Start", endpoint: $draft.start, candidates: draft.candidates)
                } label: {
                    LabeledContent("Start", value: endpointSummary(draft.start))
                }
                NavigationLink {
                    RouteEndpointEditor(title: "Finish", endpoint: $draft.finish,
                                        candidates: draft.candidates, allowsReturn: true)
                } label: {
                    LabeledContent("Finish", value: finishSummary)
                }
            }

            Section {
                if draft.candidates.isEmpty {
                    Text("No spots in this plan. You can still set a start and finish.")
                        .foregroundStyle(.secondary)
                }
                ForEach($draft.candidates) { $candidate in
                    NavigationLink {
                        RouteStopEditor(candidate: $candidate)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(candidate.name)
                            Text(candidate.isRequired ? "Required" : "Optional")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            if !candidate.coordinate.isValid {
                                RouteFieldError("Fix coordinates in Plan Detail.")
                            }
                        }
                    }
                }
            } header: {
                Text("Stops")
            } footer: {
                Text("Leaving route planning discards this draft.")
            }
        }
        .navigationTitle("Plan Route")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var finishSummary: String {
        guard draft.finish.choice == .returnToStart else { return endpointSummary(draft.finish) }
        guard let name = draft.name(for: draft.resolvedFinish) else {
            return String(localized: "Return to Start (Set Start First)")
        }
        return String(localized: "Return to \(name)")
    }

    private func endpointSummary(_ endpoint: RoutePlanningDraft.Endpoint) -> String {
        if let name = draft.name(for: endpoint) { return name }
        return endpoint.choice == .custom
            ? String(localized: "Complete Location")
            : String(localized: "Choose Location")
    }
}

private struct RouteEndpointEditor: View {
    let title: LocalizedStringKey
    @Binding var endpoint: RoutePlanningDraft.Endpoint
    let candidates: [RoutePlanningDraft.Candidate]
    var allowsReturn = false
    @State private var mapsImport = AppleMapsImportState()

    var body: some View {
        Form {
            Picker("Location", selection: $endpoint.choice) {
                Text("Choose Location").tag(RoutePlanningDraft.LocationChoice.unselected)
                if allowsReturn {
                    Text("Return to Start").tag(RoutePlanningDraft.LocationChoice.returnToStart)
                }
                Text("Custom Location").tag(RoutePlanningDraft.LocationChoice.custom)
                ForEach(candidates.filter { $0.coordinate.isValid }) { candidate in
                    Text(candidate.name).tag(RoutePlanningDraft.LocationChoice.spot(candidate.id))
                }
            }
            .pickerStyle(.navigationLink)

            if endpoint.choice == .custom {
                AppleMapsImportSection(state: mapsImport) { place in
                    guard endpoint.choice == .custom else { return }
                    endpoint.applyImportedLocation(coordinate: place.coordinate, name: place.name)
                }
                Section("Custom Location") {
                    TextField("Location Name", text: $endpoint.name)
                    if endpoint.trimmedName.isEmpty {
                        RouteFieldError("Enter a location name.")
                    }
                }
                CoordinateFields(latitude: $endpoint.latitude, longitude: $endpoint.longitude)
            }
        }
        .onDisappear { mapsImport.cancelImport() }
        .onChange(of: endpoint.choice) { _, choice in
            if choice != .custom { mapsImport.cancelImport() }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct RouteStopEditor: View {
    @Binding var candidate: RoutePlanningDraft.Candidate

    var body: some View {
        Form {
            Section("Visit") {
                Toggle("Required Stop", isOn: $candidate.isRequired)
                Picker("Priority", selection: $candidate.priority) {
                    Text("Low").tag(RoutePlanningProblem.Priority.low)
                    Text("Normal").tag(RoutePlanningProblem.Priority.normal)
                    Text("High").tag(RoutePlanningProblem.Priority.high)
                }
                LabeledContent("Stay Duration") {
                    TextField("Minutes", text: $candidate.durationText)
                        .multilineTextAlignment(.trailing)
                        .keyboardType(.numberPad)
                        .accessibilityLabel("Stay duration in minutes")
                    Text("min")
                        .accessibilityHidden(true)
                }
                if candidate.duration == nil {
                    RouteFieldError("Enter a positive whole number of minutes.")
                }
            }

            Section("Visit Window") {
                Toggle("Limit Visit Hours", isOn: $candidate.hasVisitWindow)
                if candidate.hasVisitWindow {
                    RouteTimeField(title: "Opens", minute: $candidate.visitHours.opensAt, suggestedMinute: 9 * 60)
                    RouteTimeField(title: "Closes", minute: $candidate.visitHours.closesAt, suggestedMinute: 17 * 60)
                    if candidate.visitHours.hasInvalidOrder {
                        RouteFieldError("Closing time must be after opening time on the same day.")
                    }
                }
            }
        }
        .navigationTitle(candidate.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct RouteTimeField: View {
    let title: LocalizedStringKey
    @Binding var minute: Int?
    let suggestedMinute: Int
    @Environment(\.locale) private var locale
    @State private var selection = RouteClock.date(for: 0)
    @State private var showingPicker = false

    var body: some View {
        Button {
            selection = RouteClock.date(for: minute ?? suggestedMinute)
            showingPicker = true
        } label: {
            LabeledContent {
                if let minute {
                    Text(verbatim: RouteClock.summary(for: minute, locale: locale))
                } else {
                    Text("Set Time")
                }
            } label: {
                Text(title)
            }
        }
        .sheet(isPresented: $showingPicker) {
            NavigationStack {
                RouteClockWheel(selection: $selection, locale: locale)
                    .accessibilityLabel(Text(title))
                    .padding()
                    .navigationTitle(title)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { showingPicker = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") {
                                minute = RouteClock.minute(of: selection)
                                showingPicker = false
                            }
                        }
                    }
            }
            .presentationDetents([.medium, .large])
        }
    }
}

private struct RouteClockWheel: UIViewRepresentable {
    @Binding var selection: Date
    let locale: Locale

    func makeCoordinator() -> Coordinator {
        Coordinator(selection: $selection)
    }

    func makeUIView(context: Context) -> UIDatePicker {
        let picker = UIDatePicker()
        picker.datePickerMode = .time
        picker.preferredDatePickerStyle = .wheels
        picker.locale = locale
        picker.calendar = RouteClock.calendar
        picker.timeZone = RouteClock.calendar.timeZone
        picker.date = selection
        picker.addTarget(context.coordinator, action: #selector(Coordinator.selectionChanged(_:)), for: .valueChanged)
        return picker
    }

    func updateUIView(_ picker: UIDatePicker, context: Context) {
        context.coordinator.selection = $selection
        if picker.locale != locale { picker.locale = locale }
        if picker.date != selection { picker.setDate(selection, animated: false) }
    }

    final class Coordinator: NSObject {
        var selection: Binding<Date>

        init(selection: Binding<Date>) {
            self.selection = selection
        }

        @objc func selectionChanged(_ picker: UIDatePicker) {
            selection.wrappedValue = picker.date
        }
    }
}

private struct RouteTimeZonePicker: View {
    @Binding var selection: TimeZone
    let deviceTimeZone: TimeZone
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss

    private var matchingIdentifiers: [String] {
        TimeZone.knownTimeZoneIdentifiers.filter { identifier in
            search.isEmpty || timeZoneName(identifier).localizedStandardContains(search)
        }
    }

    var body: some View {
        List {
            if search.isEmpty {
                zoneRow(deviceTimeZone, title: String(localized: "Device Time Zone"))
            }
            ForEach(matchingIdentifiers, id: \.self) { identifier in
                if let zone = TimeZone(identifier: identifier), !search.isEmpty || zone != deviceTimeZone {
                    zoneRow(zone, title: timeZoneName(identifier))
                }
            }
        }
        .navigationTitle("Time Zone")
        .searchable(text: $search, prompt: "Search by city or region")
    }

    private func zoneRow(_ zone: TimeZone, title: String) -> some View {
        Button {
            selection = zone
            dismiss()
        } label: {
            if selection == zone {
                Label(title, systemImage: "checkmark")
            } else {
                Text(title)
            }
        }
        .accessibilityAddTraits(selection == zone ? .isSelected : [])
    }
}

private struct RouteFieldError: View {
    let message: LocalizedStringKey

    init(_ message: LocalizedStringKey) {
        self.message = message
    }

    var body: some View {
        Text(message)
            .font(.caption)
            .foregroundStyle(.red)
    }
}

private func timeZoneName(_ identifier: String) -> String {
    identifier.replacingOccurrences(of: "_", with: " ")
}
