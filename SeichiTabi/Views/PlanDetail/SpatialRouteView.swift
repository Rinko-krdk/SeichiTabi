import SwiftUI
import SwiftData
import MapKit

struct SpatialRouteView: View {
    let plan: PilgrimagePlan
    let spotsByID: [UUID: PilgrimageSpot]
    @State private var model: SpatialRouteModel
    @State private var showsProposal = false
    @State private var saveMessage: LocalizedStringKey?
    @Environment(\.modelContext) private var context

    init(plan: PilgrimagePlan) {
        self.plan = plan
        var indexed: [UUID: PilgrimageSpot] = [:]
        let places = plan.spots.sorted {
            $0.name < $1.name
        }.map { spot in
            var id = spot.routePlanningID ?? UUID()
            if indexed[id] != nil { id = UUID() }
            indexed[id] = spot
            return SpatialRouteModel.Place(id: id, name: spot.name,
                coordinate: .init(latitude: spot.latitude, longitude: spot.longitude))
        }
        spotsByID = indexed
        let provider = ValhallaWalkingProvider(
            matrixURL: Bundle.main.object(forInfoDictionaryKey: "ValhallaMatrixURL") as? String,
            routeURL: Bundle.main.object(forInfoDictionaryKey: "ValhallaRouteURL") as? String)
        _model = State(initialValue: SpatialRouteModel(places: places, settings: try? plan.readRoutePlanningSettings(),
            provider: provider, matrixConfigured: provider.matrixURL != nil, geometryConfigured: provider.routeURL != nil))
    }

    var body: some View {
        List {
            if model.isWorking {
                Section {
                    ProgressView("Checking walking routes…")
                    Button("Cancel Request", role: .cancel, action: model.cancel)
                }
            }
            input
            controls
            if model.proposal != nil {
                Section {
                    Button("Review Recommendation") { showsProposal = true }
                }
            }
            let groups = model.arrangement.groups
            if let first = groups.first, let id = first.spotIDs.first, let place = model.locations[id],
               let start = model.coordinate(for: model.start) {
                connection("Start to First Group", from: start, to: place, walking: true)
            }
            ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                groupSection(group, index: index)
                if groups.indices.contains(index + 1), let fromID = group.spotIDs.last,
                   let toID = groups[index + 1].spotIDs.first,
                   let from = model.locations[fromID], let to = model.locations[toID] {
                    connection("\(name(fromID)) → \(name(toID))", from: from, to: to, walking: false)
                }
            }
            if let last = groups.last?.spotIDs.last, let place = model.locations[last],
               let finish = model.coordinate(for: model.finish) {
                connection("Last Group to Finish", from: place, to: finish, walking: true)
            }
        }
        .navigationTitle("Pilgrimage Planning")
        .navigationBarTitleDisplayMode(.inline)
        .task { if !model.arrangement.groups.isEmpty { model.refresh() } }
        .onDisappear { if model.isWorking { model.cancel() } }
        .onChange(of: model.hasUnsavedChanges) { _, dirty in
            if dirty { saveMessage = nil }
        }
        .onChange(of: model.proposal) { _, proposal in
            if proposal != nil { showsProposal = true }
        }
        .sheet(isPresented: $showsProposal, onDismiss: model.dismissProposal) { proposalSheet }
    }

    private var input: some View {
        Group {
            Section {
                if model.places.isEmpty {
                    Text("Add places to the plan to get started.")
                }
                NavigationLink {
                    List(model.places) { place in
                        let locked = model.arrangement.groups.contains { $0.locked && $0.spotIDs.contains(place.id) }
                        Toggle(isOn: Binding(get: { model.selection.contains(place.id) },
                                             set: { model.select(place.id, included: $0) })) {
                            VStack(alignment: .leading) {
                                Text(place.name)
                                if !place.coordinate.isValid { Text("Fix coordinates in Plan Detail.").foregroundStyle(.secondary) }
                                if locked { Text("Unlock its group to exclude this stop.").foregroundStyle(.secondary) }
                            }
                        }
                        .disabled(locked || (!place.coordinate.isValid && !model.selection.contains(place.id)))
                    }
                    .navigationTitle("Choose Stops")
                } label: {
                    LabeledContent("Choose Stops") { Text("\(model.selection.count)") }
                }
            } footer: {
                Text("The preview supports up to \(SpatialRouteModel.previewLimit) stops per recommendation.")
            }
            Section("Optional Anchors") {
                anchorEditor("Start", value: Binding(get: { model.start }, set: { model.start = $0 }), roundTrip: false)
                anchorEditor("Finish", value: Binding(get: { model.finish }, set: { model.finish = $0 }), roundTrip: true)
            }
            Section("Walking Preference") {
                Stepper(value: Binding(get: { model.arrangement.preference.minutes },
                                      set: { value in updatePreference { $0.minutes = value } }),
                        in: 5...180, step: 5) {
                    Text("Per group: \(model.arrangement.preference.minutes) min")
                }
                Toggle("Treat as Maximum", isOn: Binding(get: { model.arrangement.preference.strict },
                                                         set: { value in updatePreference { $0.strict = value } }))
                if model.arrangement.preference.strict {
                    Stepper(value: Binding(get: { model.arrangement.preference.maximumLeg },
                                          set: { value in updatePreference { $0.maximumLeg = value } }),
                            in: 5...180, step: 5) {
                        Text("Per walking leg: \(model.arrangement.preference.maximumLeg) min")
                    }
                }
            }
        }
    }

    private var controls: some View {
        Section("Arrangement") {
            Button(model.arrangement.groups.isEmpty ? "Recommend Groups" : "Reoptimize Groups",
                   systemImage: "point.3.connected.trianglepath.dotted") { model.recommend() }
                .disabled(!model.readyToRecommend || model.isWorking)
            if !model.arrangement.groups.isEmpty {
                Button("Refresh Walking Routes", systemImage: "arrow.clockwise") { model.refresh(force: true) }
                    .disabled(model.isWorking)
                Button("Save Arrangement", systemImage: "square.and.arrow.down", action: save)
                    .disabled(!model.hasUnsavedChanges || model.isWorking)
            }
            if let saveMessage { Text(saveMessage).foregroundStyle(.secondary) }
            if !model.matrixConfigured { Text("Walking costs aren't configured for this build.").foregroundStyle(.secondary) }
            if !model.geometryConfigured { Text("Walking geometry isn't configured for this build.").foregroundStyle(.secondary) }
            if model.failed { Text("Couldn't update the arrangement. Try again.").foregroundStyle(.secondary) }
        }
    }

    private func groupSection(_ group: SpatialRouteArrangement.Group, index: Int) -> some View {
        Section {
            ForEach(Array(group.spotIDs.enumerated()), id: \.element) { offset, id in
                Menu {
                    if let source = sourceURL(id) { Link("Open Spot Source", destination: source) }
                    if !group.locked {
                        if offset > 0 { Button("Move Earlier") { model.moveSpot(id, in: group.id, by: -1) } }
                        if offset + 1 < group.spotIDs.count { Button("Move Later") { model.moveSpot(id, in: group.id, by: 1) } }
                        if group.spotIDs.count > 1 { Button("Move to New Group") { model.moveSpot(id, to: nil) } }
                        ForEach(Array(model.arrangement.groups.enumerated()), id: \.element.id) { targetIndex, target in
                            if target.id != group.id, !target.locked {
                                Button("Move to Group \(targetIndex + 1)") { model.moveSpot(id, to: target.id) }
                            }
                        }
                    }
                } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(name(id))
                            if offset > 0, let from = model.locations[group.spotIDs[offset - 1]], let to = model.locations[id] {
                                legSummary(model.state(.init(from: from, to: to)))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if !group.locked || sourceURL(id) != nil { Image(systemName: "ellipsis.circle") }
                    }
                }
                .disabled(group.locked && sourceURL(id) == nil)
            }
            walkingSummary(group)
            Menu("Group Actions", systemImage: "ellipsis.circle") {
                Button(group.locked ? "Unlock Group" : "Lock Group") { model.setLock(group.id) }
                if !group.locked {
                    if index > 0 { Button("Move Group Earlier") { model.moveGroup(group.id, by: -1) } }
                    if index + 1 < model.arrangement.groups.count {
                        Button("Move Group Later") { model.moveGroup(group.id, by: 1) }
                    }
                    ForEach(Array(model.arrangement.groups.enumerated()), id: \.element.id) { targetIndex, target in
                        if target.id != group.id, !target.locked {
                            Button("Merge into Group \(targetIndex + 1)") { model.merge(group.id, into: target.id) }
                        }
                    }
                }
            }
        } header: {
            Label("Walking Group \(index + 1)", systemImage: group.locked ? "lock" : "figure.walk")
        }
    }

    private func legSummary(_ state: WalkingRouting.State) -> Text {
        switch state {
        case .known(let cost):
            let distance = Measurement(value: cost.metres, unit: UnitLength.meters)
                .formatted(.measurement(width: .abbreviated))
            return Text("\(distance) · \(cost.minutes) min")
        case .unreachable: return Text("Walking Route Unavailable")
        case .unknown, .temporaryFailure: return Text("Walking Estimate Pending")
        }
    }

    @ViewBuilder
    private func walkingSummary(_ group: SpatialRouteArrangement.Group) -> some View {
        let legs = model.legs(in: group)
        let known = legs.compactMap { model.state($0).cost }
        let seconds = known.reduce(0) { $0 + $1.seconds }
        let metres = known.reduce(0) { $0 + $1.metres }
        let complete = known.count == max(0, group.spotIDs.count - 1)
        if complete || !known.isEmpty {
            let distance = Measurement(value: metres, unit: UnitLength.meters).formatted(.measurement(width: .abbreviated))
            LabeledContent(complete ? "Walking" : "Known Walking Segments") {
                Text("\(distance) · \(Int(ceil(seconds / 60))) min")
            }
        }
        if group.spotIDs.count == 1, model.selection.count > 1,
           let id = group.spotIDs.first, let coordinate = model.locations[id] {
            let nearby = model.selection.subtracting([id]).compactMap { model.locations[$0] }
            let possible = nearby.flatMap { other in
                [model.state(.init(from: coordinate, to: other)), model.state(.init(from: other, to: coordinate))]
            }
            if !possible.contains(where: { $0.cost != nil }) {
                Text(possible.contains(where: \.needsData) ? "Connections still need walking estimates." : "Other selected stops are unreachable on foot.")
                    .foregroundStyle(.secondary)
            }
        }
        if !complete {
            Text(legs.contains { model.state($0) == .unreachable } ? "Walking Route Unavailable" : "Walking Estimate Pending")
                .foregroundStyle(.secondary)
        }
        let preference = model.arrangement.preference
        if seconds > Double(preference.minutes * 60) ||
           (preference.strict && known.contains { $0.seconds > Double(preference.maximumLeg * 60) }) {
            Text(preference.strict ? "Exceeds Walking Limit" : "Exceeds Walking Preference")
                .foregroundStyle(.secondary)
        }
        let shapes = legs.compactMap { model.geometries[$0] }
        if legs.contains(where: { model.geometryFailures.contains($0) }) {
            Text("Some walking routes couldn't be drawn.").foregroundStyle(.secondary)
        }
        if shapes.contains(where: { shape in
            guard let matrix = model.state(shape.leg).cost else { return false }
            return shape.cost.minutes != matrix.minutes ||
                abs(shape.cost.metres - matrix.metres) > max(100, matrix.metres * 0.25)
        }) {
            Text("The route shape and matrix estimate differ.").foregroundStyle(.secondary)
        }
        if !shapes.isEmpty {
            Map(interactionModes: []) {
                ForEach(shapes, id: \.leg) { shape in
                    MapPolyline(coordinates: shape.coordinates.map {
                        CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)
                    }).stroke(.blue, lineWidth: 4)
                }
            }
            .frame(height: 160)
            .accessibilityLabel("Known walking route")
        }
    }

    @ViewBuilder
    private func connection(_ title: String, from: SpotCoordinate, to: SpotCoordinate, walking: Bool) -> some View {
        if from != to {
            Section {
                Text(title)
                if let url = RouteMapLink.apple.url(from: from, to: to, walking: walking) {
                    Link("Open in Apple Maps", destination: url)
                }
                if let url = RouteMapLink.google.url(from: from, to: to, walking: walking) {
                    Link("Open in Google Maps", destination: url)
                }
            } header: {
                Text(walking ? "Anchor Connection" : "Between Groups")
            }
        }
    }

    private var proposalSheet: some View {
        NavigationStack {
            List {
                if model.incompleteMatrix {
                    Text("Some walking costs are missing. Separate groups may be needed until costs can be checked.")
                }
                if !model.arrangement.groups.isEmpty {
                    Section("Current Order") {
                        ForEach(model.arrangement.groups) { group in
                            Label(group.spotIDs.map(name).joined(separator: " → "), systemImage: group.locked ? "lock" : "figure.walk")
                        }
                    }
                }
                Section("Suggested Order") {
                    ForEach(model.proposal ?? []) { group in
                        Label(group.spotIDs.map(name).joined(separator: " → "), systemImage: group.locked ? "lock" : "figure.walk")
                    }
                }
            }
            .navigationTitle("Review Recommendation")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { showsProposal = false } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") { model.applyProposal(); showsProposal = false }
                }
            }
        }
    }

    private func anchorEditor(_ title: LocalizedStringKey, value: Binding<RoutePlanningSettings.Location?>,
                              roundTrip: Bool) -> some View {
        NavigationLink {
            SpatialAnchorView(selection: value, places: model.places, roundTrip: roundTrip)
        } label: {
            LabeledContent(title) {
                switch value.wrappedValue {
                case .spot(let id): Text(name(id))
                case .custom(let name, _, _): Text(name)
                case .returnToStart: Text("Return to Start")
                case nil: Text("None")
                }
            }
        }
    }

    private func sourceURL(_ id: UUID) -> URL? {
        guard let value = spotsByID[id]?.anitabiOriginURL, let url = URL(string: value),
              ["https", "http"].contains(url.scheme ?? ""), url.host != nil else { return nil }
        return url
    }

    private func name(_ id: UUID) -> String {
        model.places.first { $0.id == id }?.name ?? String(localized: "Unavailable Spot")
    }

    private func updatePreference(_ update: (inout SpatialWalkingPreference) -> Void) {
        var preference = model.arrangement.preference
        update(&preference)
        model.setPreference(preference)
    }

    private func save() {
        do {
            try PlanSaveService().saveSpatialRoute(model.arrangement, start: model.start, finish: model.finish,
                                                   for: plan, spotsByID: spotsByID, in: context)
            model.markSaved()
            saveMessage = "Arrangement Saved"
        } catch {
            saveMessage = "Couldn't save the arrangement. Your edits are still here. Try again."
        }
    }
}

private struct SpatialAnchorView: View {
    @Binding var selection: RoutePlanningSettings.Location?
    let places: [SpatialRouteModel.Place]
    let roundTrip: Bool
    @State private var name = ""
    @State private var latitude = ""
    @State private var longitude = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section {
                Button("None") { choose(nil) }
                if roundTrip { Button("Return to Start") { choose(.returnToStart) } }
                ForEach(places.filter { $0.coordinate.isValid }) { place in
                    Button(place.name) { choose(.spot(place.id)) }
                }
            }
            Section("Custom Location") {
                TextField("Name", text: $name)
                TextField("Latitude", text: $latitude).keyboardType(.numbersAndPunctuation)
                TextField("Longitude", text: $longitude).keyboardType(.numbersAndPunctuation)
                Button("Use Custom Location") {
                    if let coordinate = SpotCoordinate.from(latitude: latitude, longitude: longitude), !trimmedName.isEmpty {
                        choose(.custom(name: trimmedName, latitude: coordinate.latitude, longitude: coordinate.longitude))
                    }
                }
                .disabled(trimmedName.isEmpty || SpotCoordinate.from(latitude: latitude, longitude: longitude) == nil)
            }
        }
        .navigationTitle("Choose Anchor")
        .onAppear {
            if case .custom(let value, let lat, let lon) = selection {
                name = value
                latitude = SpotCoordinate.text(for: lat)
                longitude = SpotCoordinate.text(for: lon)
            }
        }
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func choose(_ location: RoutePlanningSettings.Location?) {
        selection = location
        dismiss()
    }
}
