import MapKit
import SwiftData
import SwiftUI

struct AtlasSpotDetailView: View {
    let point: AtlasPoint
    let model: AtlasViewModel
    var showOnMap: ((AtlasPoint) -> Void)?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.modelContext) private var modelContext
    @Query private var savedPlaces: [SavedPlace]
    @State private var place = AtlasPlaceDetailModel()
    @State private var actionError: String?
    @State private var showsMetadata = false
    @State private var showAddToGuide = false
    @State private var showCheckIn = false

    private var savedPlace: SavedPlace? {
        savedPlaces.first { $0.atlasKey == point.id }
    }

    private var isFavorite: Bool { savedPlace?.isFavorite ?? false }

    private var title: String {
        (savedPlace?.name == String(localized: "Pilgrimage Location") ? nil : savedPlace?.name)
            ?? place.detail?.name ?? place.detail?.localizedName ?? place.publicTitle
            ?? String(localized: "Pilgrimage Location")
    }

    private var workTitle: String {
        model.index?.worksByID[point.id.bangumiID]?.title
            ?? savedPlace?.sourceAnimeTitle
            ?? String(localized: "Unknown Work")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                hero

                VStack(alignment: .leading, spacing: 12) {
                    Text(title)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.primary)
                        .accessibilityAddTraits(.isHeader)
                    Text(workTitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    weather
                    actions.padding(.top, 4)
                }

                if place.credit != nil || place.imageSource != nil {
                    imageAttribution
                }

                if let note = place.detail?.note, !note.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("About This Location").font(.headline)
                        Text(note).font(.body).foregroundStyle(.secondary)
                    }
                }

                if let savedPlace {
                    NavigationLink {
                        PlaceDetailView(place: savedPlace)
                    } label: {
                        Label("My Place Details", systemImage: "person.crop.rectangle")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.bordered)
                }

                nearby
                metadata
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 28)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemGroupedBackground))
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle("")
        .task(id: model.detailRevision) {
            await place.load(point: point, atlas: model)
            guard !Task.isCancelled, savedPlace != nil else { return }
            do {
                _ = try SavedPlaceService().savedPlace(for: point, title: title,
                                                       workTitle: workTitle, snapshot: place.snapshot,
                                                       in: modelContext)
            } catch {
                actionError = String(localized: "The place details could not be saved. Please try again.")
            }
        }
        .alert("Could Not Complete Action", isPresented: Binding(
            get: { actionError != nil },
            set: { if !$0 { actionError = nil } }
        )) {
            Button("OK") { actionError = nil }
        } message: {
            Text(actionError ?? "")
        }
        .sheet(isPresented: $showAddToGuide) {
            AddToGuideView(point: point, title: title, workTitle: workTitle, snapshot: place.snapshot)
        }
        .sheet(isPresented: $showCheckIn) {
            NavigationStack {
                List {
                    Section("Check In") {
                        VisitCheckInControl(coordinate: point.coordinate,
                                            visits: savedPlace?.visitLogs ?? []) { location, now in
                            _ = try SavedPlaceService().checkIn(
                                for: point, title: title, workTitle: workTitle,
                                snapshot: place.snapshot, location: location, at: now,
                                in: modelContext
                            )
                        }
                    }
                }
                .navigationTitle("Check In")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { showCheckIn = false }
                    }
                }
            }
            .presentationDetents([.medium])
        }
    }

    private var hero: some View {
        Color(.secondarySystemGroupedBackground)
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                GeometryReader { geometry in
                    Group {
                        switch place.imageState {
                        case .available(let image):
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                                .frame(width: geometry.size.width, height: geometry.size.height)
                                .accessibilityLabel("Reference screenshot for \(title)")
                        case .loading:
                            ProgressView("Loading reference image")
                                .font(.subheadline)
                        case .unavailable:
                            imagePlaceholder("No Reference Image", symbol: "photo")
                        case .failed:
                            VStack(spacing: 10) {
                                imagePlaceholder("Image Unavailable", symbol: "photo.badge.exclamationmark")
                                Button("Retry", systemImage: "arrow.clockwise") {
                                    Task { await place.loadImage(point: point, atlas: model) }
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                    .frame(width: geometry.size.width, height: geometry.size.height)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func imagePlaceholder(_ title: LocalizedStringKey, symbol: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.title2)
            Text(title).font(.subheadline)
        }
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .padding()
    }

    private var weather: some View {
        HStack(spacing: 8) {
            switch place.weather {
            case .loading:
                ProgressView().controlSize(.small)
                Text("Loading weather")
            case .unavailable:
                Image(systemName: "cloud")
                Text("Weather unavailable")
            case .available(let symbol, let temperature, let description):
                Image(systemName: symbol)
                Text(temperature).fontWeight(.medium)
                Text(description)
            }
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }

    private var actions: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            Button(action: navigate) {
                Label("Navigate", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                    .frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.borderedProminent)

            Button {
                do {
                    _ = try SavedPlaceService().toggleFavorite(
                        for: point, title: title, workTitle: workTitle,
                        snapshot: place.snapshot, in: modelContext
                    )
                } catch {
                    actionError = String(localized: "Your favorite could not be saved. Please try again.")
                }
            } label: {
                Label(isFavorite ? "Saved" : "Favorite",
                      systemImage: isFavorite ? "heart.fill" : "heart")
                    .frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.bordered)
            .accessibilityValue(isFavorite ? "Saved" : "Not saved")

            Menu {
                Button("Add to Guide", systemImage: "text.badge.plus") { showAddToGuide = true }
                Button("Check In", systemImage: "location.circle") { showCheckIn = true }
            } label: {
                Label("More", systemImage: "ellipsis.circle")
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 36, minHeight: 36)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("More Actions")
        }
        .controlSize(.large)
        .buttonBorderShape(.roundedRectangle(radius: 14))
    }

    private var imageAttribution: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let credit = place.credit {
                Text(credit).fontWeight(.medium)
            }
            if let contributor = place.contributor {
                Text("Contributor \(contributor)")
            }
            if let url = place.sourceURL {
                Link("Original source", destination: url)
            } else if let source = place.imageSource {
                Text(source)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private var nearby: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Nearby in This Work").font(.headline)
            VStack(spacing: 0) {
                if place.nearby.isEmpty {
                    Text("No other locations from this work within 5 km.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                }
                ForEach(place.nearby) { location in
                    NavigationLink {
                        AtlasSpotDetailView(point: location.point, model: model, showOnMap: showOnMap)
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(place.nearbyNames[location.id] ?? String(localized: "Nearby Location"))
                                    .foregroundStyle(.primary)
                                Text(location.point.coordinate.atlasLabel)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                            Text(distanceLabel(location.distance))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(16)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if location.id != place.nearby.last?.id { Divider().padding(.leading, 16) }
                }
            }
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
            if !place.nearby.isEmpty {
                Text("Straight-line distance from this location.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var metadata: some View {
        DisclosureGroup("Location Details", isExpanded: $showsMetadata) {
            VStack(alignment: .leading, spacing: 14) {
                LabeledContent("Coordinates", value: point.coordinate.atlasLabel)
                    .textSelection(.enabled)
                LabeledContent("Bangumi ID", value: String(point.id.bangumiID))
                LabeledContent("Point ID", value: point.id.pointID)
                if let episode = place.detail?.episode { LabeledContent("Episode", value: episode) }
                if let time = place.detail?.timecode {
                    if let seconds = Int(time), seconds >= 0 {
                        LabeledContent("Timecode", value: Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond)))
                    } else {
                        LabeledContent("Scene reference", value: time)
                    }
                }
                if let workIcon = place.workIcon {
                    LabeledContent("Work icon credit", value: "\(workIcon.credit) · \(workIcon.source)")
                }
                if place.contributor == nil, let contributor = place.detail?.contributorID {
                    LabeledContent("Contributor ID", value: contributor)
                }
                if place.credit == nil, let credit = place.detail?.credit { Text(credit) }
                if let url = place.detail?.sourceLink, url != place.sourceURL {
                    Link("Catalogue source", destination: url)
                }
                if let url = AtlasPublicScreenshots.pointMapURL(for: point.id) {
                    Link("Open this spot in Anitabi", destination: url)
                }
                if let url = URL(string: "https://bgm.tv/subject/\(point.id.bangumiID)") {
                    Link("Work on Bangumi", destination: url)
                }
                if let showOnMap {
                    Button("Show on Map", systemImage: "map") { showOnMap(point) }
                }
                if let error = place.detailError {
                    Text(error).foregroundStyle(.secondary)
                }
            }
            .font(.footnote)
            .padding(.top, 16)
        }
        .font(.subheadline.weight(.medium))
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    private func navigate() {
        guard let item = AtlasPlaceActions.navigationItem(for: point, title: title) else {
            actionError = String(localized: "This location does not have valid coordinates.")
            return
        }
        if !item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking]) {
            actionError = String(localized: "Apple Maps could not be opened.")
        }
    }

    private func distanceLabel(_ meters: Double) -> String {
        let distance = meters < 1_000
            ? Measurement(value: meters, unit: UnitLength.meters)
            : Measurement(value: meters / 1_000, unit: UnitLength.kilometers)
        return distance.formatted(.measurement(width: .abbreviated, usage: .asProvided,
            numberFormatStyle: .number.precision(.fractionLength(0...(meters < 1_000 ? 0 : 1)))))
    }
}
