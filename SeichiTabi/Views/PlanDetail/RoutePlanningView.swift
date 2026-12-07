import SwiftUI
import SwiftData
import UIKit

struct RoutePlanningView: View {
    let plan: PilgrimagePlan
    @State private var draft: RoutePlanningDraft
    @State private var spotsByID: [UUID: PilgrimageSpot]
    @State private var model = RoutePlanningViewModel()
    @State private var showsResult = false
    @State private var groupedPreview: GroupedRoutePreviewModel?
    @State private var showsGroupedPreview = false
    @State private var routeSaveFailed = false
    @Environment(\.locale) private var locale
    @Environment(\.modelContext) private var modelContext

    init(plan: PilgrimagePlan) {
        self.plan = plan
        var spotsByID: [UUID: PilgrimageSpot] = [:]
        let candidates = plan.spots.map { spot in
            let id = spot.routePlanningID ?? UUID()
            spotsByID[id] = spot
            return RoutePlanningDraft.Candidate(
                id: id,
                name: spot.name,
                coordinate: SpotCoordinate(latitude: spot.latitude, longitude: spot.longitude)
            )
        }
        _spotsByID = State(initialValue: spotsByID)
        _draft = State(initialValue: RoutePlanningDraft(tripDate: plan.date, candidates: candidates,
                                                       settings: try? plan.readRoutePlanningSettings()))
    }

    var body: some View {
        Form {
            if routeSaveFailed {
                Section {
                    RouteFieldError("Couldn't save the start, finish, or times.")
                    Button("Retry Saving", action: saveRouteSettings)
                }
            }
            Section("Trip Time") {
                LabeledContent("Trip Date") {
                    Text(verbatim: Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale,
                                                    timeZone: draft.dateDisplayTimeZone).format(draft.tripDate))
                }
                NavigationLink {
                    RouteTimeZonePicker(selection: editableDraft.timeZone, deviceTimeZone: draft.dateDisplayTimeZone)
                } label: {
                    LabeledContent("Time Zone", value: timeZoneName(draft.timeZone.identifier))
                }
                RouteTimeField(title: "Departure", minute: editableDraft.hours.opensAt, suggestedMinute: 9 * 60)
                if model.validationIssues.contains(.missingDeparture) {
                    RouteFieldError("Set the departure time.")
                }
                RouteTimeField(title: "Latest Arrival", minute: editableDraft.hours.closesAt, suggestedMinute: 18 * 60)
                if model.validationIssues.contains(.missingLatestArrival) {
                    RouteFieldError("Set the latest arrival time.")
                } else if draft.hours.hasInvalidOrder {
                    RouteFieldError("Latest arrival must be after departure on the same day.")
                }
            }

            Section("Start & Finish") {
                NavigationLink {
                    RouteEndpointEditor(title: "Start", endpoint: editableDraft.start, candidates: draft.candidates)
                } label: {
                    LabeledContent("Start", value: endpointSummary(draft.start))
                }
                if model.validationIssues.contains(.invalidStart) {
                    RouteFieldError("Choose a start with a name and valid coordinates.")
                }
                NavigationLink {
                    RouteEndpointEditor(title: "Finish", endpoint: editableDraft.finish,
                                        candidates: draft.candidates, allowsReturn: true)
                } label: {
                    LabeledContent("Finish", value: finishSummary)
                }
                if model.validationIssues.contains(.invalidFinish) {
                    RouteFieldError("Choose a finish with a name and valid coordinates.")
                }
            }

            Section {
                if draft.candidates.isEmpty {
                    Text("No spots in this plan. You can still set a start and finish.")
                        .foregroundStyle(.secondary)
                } else {
                    NavigationLink {
                        RouteStopSelectionView(candidates: editableDraft.candidates)
                    } label: {
                        LabeledContent("Choose Stops", value: "\(includedStopCount) of \(RoutePlanningSnapshot.maxCandidates)")
                    }
                    if includedStopCount > RoutePlanningSnapshot.maxCandidates {
                        RouteFieldError("Choose up to \(RoutePlanningSnapshot.maxCandidates) stops to generate a route.")
                    }
                }
                ForEach(editableDraft.candidates) { $candidate in
                    NavigationLink {
                        RouteStopEditor(candidate: $candidate, model: model)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(candidate.name)
                            Text(stopStatus(candidate))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            if !candidate.coordinate.isValid {
                                RouteFieldError("Fix coordinates in Plan Detail.")
                            }
                            if model.validationIssues.contains(.invalidDuration(candidate.id)) {
                                RouteFieldError("Set a positive stay duration.")
                            }
                            if model.validationIssues.contains(.incompleteVisitWindow(candidate.id)) ||
                                model.validationIssues.contains(.invalidVisitWindow(candidate.id)) {
                                RouteFieldError("Complete or correct this visit window.")
                            }
                        }
                    }
                }
            } header: {
                Text("Stops")
            } footer: {
                Text("Start, finish, and valid trip times are saved with the plan. Stop constraints and results last until you leave.")
            }

            generationSection
        }
        .navigationTitle("Plan Route")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showsResult) {
            if let result = model.result {
                RoutePlanningResultView(result: result, isStale: model.isResultStale)
            }
        }
        .navigationDestination(isPresented: $showsGroupedPreview) {
            if let groupedPreview {
                GroupedRoutePreviewView(model: groupedPreview)
            }
        }
        .onChange(of: model.result?.id) { _, id in
            if id != nil { showsResult = true }
        }
        .onDisappear { model.cancelGeneration() }
    }

    private var editableDraft: Binding<RoutePlanningDraft> {
        Binding(get: { draft }, set: { updated in
            guard updated != draft else { return }
            let routeSettingsChanged = updated.start != draft.start || updated.finish != draft.finish
                || updated.hours != draft.hours
            draft = updated
            model.draftDidChange(updated)
            groupedPreview = nil
            if routeSettingsChanged { saveRouteSettings() }
        })
    }

    private func saveRouteSettings() {
        do {
            try PlanSaveService().saveRouteSettings(draft, for: plan, spotsByID: spotsByID, in: modelContext)
            routeSaveFailed = false
        } catch {
            routeSaveFailed = true
        }
    }

    private var includedStopCount: Int {
        draft.candidates.count(where: \.participates)
    }

    private func stopStatus(_ candidate: RoutePlanningDraft.Candidate) -> LocalizedStringKey {
        if candidate.isRequired { return "Required" }
        return candidate.isIncluded ? "Optional" : "Excluded"
    }

    private var generationSection: some View {
        Section("Route Options") {
            switch model.phase {
            case .idle:
                EmptyView()
            case .estimating(let completed, let total):
                ProgressView(value: Double(completed), total: Double(max(total, 1))) {
                    Text("Checking walking times…")
                } currentValueLabel: {
                    Text("\(completed) of \(total) legs checked")
                }
                Button("Cancel") { model.cancelGeneration() }
            case .missingEstimates(let legs):
                RouteFieldError("Walking times are missing for these legs.")
                ForEach(legs) { leg in
                    Text("\(leg.fromName) → \(leg.toName)")
                        .foregroundStyle(.secondary)
                }
            case .infeasible(let names):
                RouteFieldError("No route fits the current constraints and walking times.")
                ForEach(Array(names.enumerated()), id: \.offset) { _, name in
                    Text("\(name) needs more time than its available visit window.")
                        .foregroundStyle(.secondary)
                }
            case .configurationUnavailable:
                RouteFieldError("Walking estimates aren't configured for this build.")
            case .failed:
                RouteFieldError("Couldn't generate a route. Please try again.")
            }

            if !model.isGenerating {
                if !model.validationIssues.isEmpty {
                    RouteFieldError("Review the highlighted fields above.")
                }
                Button(generationActionTitle, systemImage: "figure.walk", action: generate)
                Button("Preview Grouped Route", systemImage: "point.3.connected.trianglepath.dotted") {
                    guard let snapshot = model.snapshotForPreview(draft) else { return }
                    if groupedPreview == nil {
                        groupedPreview = GroupedRoutePreviewModel(snapshot: snapshot)
                    }
                    showsGroupedPreview = true
                }
                if model.result != nil {
                    Button(model.isResultStale ? "View Previous Route" : "View Route") {
                        showsResult = true
                    }
                }
            }
        }
    }

    private var generationActionTitle: LocalizedStringKey {
        model.hasMissingEstimates ? "Retry Walking Times" : "Generate Route"
    }

    private func generate() {
        let service = WalkingTravelTimeService()
        model.generate(draft, estimate: service.estimates)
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

private struct RouteStopSelectionView: View {
    @Binding var candidates: [RoutePlanningDraft.Candidate]

    var body: some View {
        Form {
            Section {
                ForEach($candidates) { $candidate in
                    if candidate.isRequired {
                        LabeledContent(candidate.name, value: String(localized: "Required"))
                    } else {
                        Toggle(candidate.name, isOn: $candidate.isIncluded)
                    }
                }
            } footer: {
                Text("Choose up to \(RoutePlanningSnapshot.maxCandidates) stops. Required stops are included.")
            }
        }
        .navigationTitle("Choose Stops")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct RouteStopEditor: View {
    @Binding var candidate: RoutePlanningDraft.Candidate
    let model: RoutePlanningViewModel

    var body: some View {
        Form {
            Section("Visit") {
                Toggle("Required Stop", isOn: Binding(
                    get: { candidate.isRequired },
                    set: { isRequired in
                        candidate.isRequired = isRequired
                        if isRequired { candidate.isIncluded = true }
                    }
                ))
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
                    } else if model.validationIssues.contains(.incompleteVisitWindow(candidate.id)) {
                        RouteFieldError("Set both opening and closing times.")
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
