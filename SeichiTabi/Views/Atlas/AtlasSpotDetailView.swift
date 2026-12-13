import SwiftUI
import UIKit

struct AtlasSpotDetailView: View {
    let point: AtlasPoint
    let model: AtlasViewModel
    var showOnMap: ((AtlasPoint) -> Void)?

    @State private var detail: AtlasSpotDetail?
    @State private var localScreenshot: AtlasArtwork?
    @State private var checkedLocalScreenshot = false
    @State private var checkedCatalogueDetail = false
    @State private var workIcon: AtlasArtwork?
    @State private var nearby: [AtlasNearbyLocation] = []
    @State private var nearbyNames: [AnitabiSourceKey: String] = [:]
    @State private var loadError: String?
    @State private var isLoading = true

    var body: some View {
        List {
            screenshotSection

            Section {
                if let work = model.index?.worksByID[point.id.bangumiID] {
                    LabeledContent("Work", value: work.title)
                    if let series = AtlasSeries.containing(workID: work.id), series.title != work.title {
                        LabeledContent("Series", value: series.title)
                    }
                }
                LabeledContent("Coordinates", value: point.coordinate.atlasLabel)
                if let episode = detail?.episode {
                    LabeledContent("Episode", value: episode)
                }
                if let timecode = detail?.timecode {
                    if let seconds = Int(timecode), seconds >= 0 {
                        LabeledContent("Timecode", value: Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond)))
                    } else {
                        LabeledContent("Reference", value: timecode)
                    }
                }
                if detail?.isFolder == true {
                    Label("Location group", systemImage: "folder")
                }
                if let showOnMap {
                    Button("Show on Map", systemImage: "map") { showOnMap(point) }
                }
            }

            if let note = detail?.note {
                Section("Location Note") { Text(note) }
            }

            if detail == nil {
                Section {
                    if isLoading {
                        ProgressView("Loading location details")
                    } else {
                        Text("This location is available from the coordinate index.")
                        if let loadError {
                            Text(loadError).font(.caption).foregroundStyle(.secondary)
                            Button("Retry Details") { Task { await loadDetail() } }
                        }
                    }
                }
            }

            nearbySection

            Section("Source") {
                if let origin = detail?.catalogueOrigin?.host {
                    Text("Anitabi · \(origin)")
                } else {
                    Text("Anitabi")
                }
                LabeledContent("Bangumi ID", value: String(point.id.bangumiID))
                LabeledContent("Point ID", value: point.id.pointID)
                if remoteScreenshot == nil {
                    if let credit = detail?.credit {
                        Text(credit)
                    }
                    if let contributor = detail?.contributorID {
                        LabeledContent("Contributor ID", value: contributor)
                    }
                    if let origin = detail?.sourceLink {
                        Link("Original source", destination: origin)
                    }
                }
                if let workIcon {
                    LabeledContent("Work icon credit", value: "\(workIcon.credit) · \(workIcon.source)")
                } else if model.covers != nil,
                          let workURL = URL(string: "https://bgm.tv/subject/\(point.id.bangumiID)") {
                    Link("Work and cover on Bangumi", destination: workURL)
                }
                Link("Anitabi Map", destination: URL(string: "https://anitabi.cn/map")!)
            }
        }
        .navigationTitle(detail?.name ?? detail?.localizedName ?? String(localized: "Location"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: model.detailRevision) { await load() }
        .task(id: point.id) {
            let screenshot = await model.media.screenshot(for: point.id)
            guard !Task.isCancelled else { return }
            localScreenshot = screenshot
            checkedLocalScreenshot = true
            workIcon = await model.media.icons(for: [point.id.bangumiID])[point.id.bangumiID]
        }
    }

    private var remoteScreenshot: (detail: AtlasSpotDetail, network: AnitabiAtlasClient, url: URL)? {
        guard checkedLocalScreenshot, localScreenshot == nil, let detail, let network = model.network,
              let url = network.screenshotURL(for: detail) else { return nil }
        return (detail, network, url)
    }

    @ViewBuilder
    private var screenshotSection: some View {
        if let localScreenshot {
            Section("Screenshot") {
                Image(decorative: localScreenshot.image, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("Reference screenshot")
                Text("\(localScreenshot.credit) · \(localScreenshot.source)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } else if let remote = remoteScreenshot {
            Section("Screenshot") {
                AtlasScreenshotImage {
                    try await remote.network.screenshot(for: remote.detail)
                }
                .id(remote.url)
                if let credit = remote.detail.credit {
                    LabeledContent("Credit", value: credit)
                }
                if let contributor = remote.detail.contributorID {
                    LabeledContent("Contributor ID", value: contributor)
                }
                if let source = remote.detail.sourceLink {
                    Link("Original source", destination: source)
                } else {
                    LabeledContent("Source", value: "Anitabi")
                }
            }
        } else if checkedLocalScreenshot, checkedCatalogueDetail, let service = model.publicScreenshots {
            Section("Screenshot") {
                AtlasPublicScreenshotView(point: point.id, service: service)
                    .id(point.id)
            }
        }
    }

    private var nearbySection: some View {
        Section {
            if nearby.isEmpty {
                Text("No other locations from this work within 5 km.")
                    .foregroundStyle(.secondary)
            }
            ForEach(nearby) { location in
                NavigationLink {
                    AtlasSpotDetailView(point: location.point, model: model, showOnMap: showOnMap)
                } label: {
                    HStack {
                        Text(nearbyNames[location.id] ?? location.point.coordinate.atlasLabel)
                        Spacer()
                        Text(distanceLabel(location.distance))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
            }
        } header: {
            Text("Nearby in This Work")
        } footer: {
            if !nearby.isEmpty { Text("Straight-line distance from this location.") }
        }
    }

    private func distanceLabel(_ meters: Double) -> String {
        let distance = meters < 1_000
            ? Measurement(value: meters, unit: UnitLength.meters)
            : Measurement(value: meters / 1_000, unit: UnitLength.kilometers)
        return distance.formatted(.measurement(width: .abbreviated, usage: .asProvided,
                                               numberFormatStyle: .number.precision(.fractionLength(0...(meters < 1_000 ? 0 : 1)))))
    }

    private func load() async {
        if let work = model.index?.worksByID[point.id.bangumiID] {
            nearby = AtlasNearbyLocation.nearest(to: point, in: work)
        }
        await loadDetail()
        var names: [AnitabiSourceKey: String] = [:]
        for location in nearby {
            guard !Task.isCancelled else { return }
            if let spot = try? await model.store.detail(for: location.id) {
                names[location.id] = spot.name ?? spot.localizedName
            }
        }
        if !Task.isCancelled { nearbyNames = names }
    }

    private func loadDetail() async {
        isLoading = true
        loadError = nil
        defer {
            isLoading = false
            if !Task.isCancelled { checkedCatalogueDetail = true }
        }
        do {
            let loaded = try await model.store.detail(for: point.id)
            if !Task.isCancelled { detail = loaded }
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }
}

private struct AtlasPublicScreenshotView: View {
    private enum State {
        case checking, found(AtlasPublicScreenshot), unavailable, failed
    }

    let point: AnitabiSourceKey
    let service: AtlasPublicScreenshots
    @State private var state = State.checking
    @State private var attempt = 0

    var body: some View {
        Group {
            switch state {
            case .checking:
                ProgressView("Checking for a screenshot")
            case .found(let reference):
                AtlasScreenshotImage {
                    try await AnitabiAtlasClient.publicScreenshot(for: reference)
                }
                LabeledContent("Credit", value: reference.credit)
                Link("Original source", destination: reference.sourceURL)
            case .unavailable:
                Text("No preview is available through Anitabi’s public API for this location.")
                    .foregroundStyle(.secondary)
                openPointOnAnitabi
            case .failed:
                Text("Could not check Anitabi for a screenshot.")
                    .foregroundStyle(.secondary)
                Button("Retry Screenshot", systemImage: "arrow.clockwise") {
                    state = .checking
                    attempt += 1
                }
                openPointOnAnitabi
            }
        }
        .task(id: attempt) {
            guard case .checking = state else { return }
            do {
                let reference = try await service.reference(for: point)
                guard !Task.isCancelled else { return }
                state = reference.map(State.found) ?? .unavailable
            } catch {
                if !Task.isCancelled { state = .failed }
            }
        }
    }

    @ViewBuilder
    private var openPointOnAnitabi: some View {
        if let url = AtlasPublicScreenshots.pointMapURL(for: point) {
            Link(destination: url) {
                Label("Open this spot in Anitabi", systemImage: "arrow.up.right")
            }
        }
    }
}

private struct AtlasScreenshotImage: View {
    let loadImage: () async throws -> Data
    @State private var attempt = 0
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .accessibilityLabel("Reference screenshot")
            } else if failed {
                Text("The screenshot is unavailable.").foregroundStyle(.secondary)
                Button("Retry Screenshot", systemImage: "arrow.clockwise") {
                    failed = false
                    attempt += 1
                }
            } else {
                ProgressView("Loading screenshot")
            }
        }
        .task(id: attempt) {
            guard image == nil, !failed, !Task.isCancelled else { return }
            do {
                let data = try await loadImage()
                try Task.checkCancellation()
                image = UIImage(data: data)
                failed = image == nil
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }
}
