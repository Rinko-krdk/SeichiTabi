import CoreGraphics
import MapKit
import SwiftData
import SwiftUI

struct AtlasMapView: View {
    private enum Panel: Identifiable {
        case browse, spot(AtlasPoint)

        var id: String {
            switch self {
            case .browse: "browse"
            case .spot(let point): "spot-\(point.id.bangumiID)-\(point.id.pointID)"
            }
        }
    }

    private struct MarkerRequest: Equatable {
        let revision: String?
        let viewport: AtlasViewport
        let filter: AtlasFilter
        let focused: AnitabiSourceKey?
    }

    private static let initialRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 36.5, longitude: 137),
        span: MKCoordinateSpan(latitudeDelta: 9, longitudeDelta: 12)
    )

    let model: AtlasViewModel
    @Binding var requestedWorkID: Int?

    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(AppPreferences.mapStyleKey) private var preferredMapStyle: PreferredMapStyle = .standard
    @Query private var savedPlaces: [SavedPlace]
    @State private var position: MapCameraPosition = .region(initialRegion)
    @State private var viewport = initialViewport
    @State private var visiblePoints: [AtlasPoint] = []
    @State private var workImages: [Int: CGImage] = [:]
    @State private var focusedPoint: AnitabiSourceKey?
    @State private var spotDisplay: AtlasViewport.SpotDisplay = .hidden
    @State private var panel: Panel?
    @Namespace private var mapScope

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            mapContent
            MapScaleView(scope: mapScope)
                .padding(.leading, 16)
                .safeAreaPadding(.bottom, 12)
        }
        .mapScope(mapScope)
    }

    private var mapContent: some View {
        Map(position: $position, scope: mapScope) {
            ForEach(visiblePoints) { point in
                Annotation("", coordinate: location(of: point), anchor: .center) {
                    Button {
                        panel = .spot(point)
                    } label: {
                        workMarker(for: point)
                            .frame(width: 32, height: 32)
                            .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 7))
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.white, lineWidth: 1.5))
                            .shadow(color: .black.opacity(0.25), radius: 3, y: 2)
                            .frame(width: 44, height: 44)
                            .contentShape(.interaction, RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(markerLabel(for: point))
                    .accessibilityHint("Opens location details")
                }
            }
        }
        .mapStyle(preferredMapStyle.mapStyle)
        .mapControls {
            MapCompass()
        }
        .onMapCameraChange(frequency: .onEnd) { context in
            viewport = AtlasViewport(rect: context.rect, cameraDistance: context.camera.distance)
        }
        .ignoresSafeArea(edges: .top)
        .overlay(alignment: .topLeading) { controls.padding() }
        .overlay(alignment: .bottom) { status.padding() }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { Task { await model.start() } }
        }
        .onChange(of: requestedWorkID, initial: true) { _, workID in
            guard let workID else { return }
            requestedWorkID = nil
            focusedPoint = nil
            model.filter.workID = workID
            if let work = model.index?.worksByID[workID] {
                frame(work.points)
            }
        }
        .onChange(of: model.index?.revision) { _, _ in
            guard let workID = model.filter.workID,
                  let work = model.index?.worksByID[workID] else { return }
            frame(work.points)
        }
        .task(id: markerRequest) { await updateMarkers(for: markerRequest) }
        .task(id: visibleWorkIDs) { await loadWorkImages(for: visibleWorkIDs) }
        .sheet(item: $panel) { panel in
            switch panel {
            case .browse:
                AtlasBrowseView(model: model, showOnMap: showOnMap, showWorkOnMap: showWorkOnMap)
            case .spot(let point):
                NavigationStack {
                    AtlasSpotDetailView(point: point, model: model)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { self.panel = nil }
                            }
                        }
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(28)
            }
        }
    }

    private var markerRequest: MarkerRequest {
        MarkerRequest(revision: model.index?.revision, viewport: viewport, filter: model.filter, focused: focusedPoint)
    }

    private var controls: some View {
        HStack(spacing: 8) {
            Button {
                panel = .browse
            } label: {
                Label(model.filter == AtlasFilter() ? "Browse Atlas" : "Atlas Filtered", systemImage: "line.3.horizontal.decrease")
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .disabled(model.index == nil && model.network == nil && savedPlaces.isEmpty)

            Button {
                fitFilter()
            } label: {
                Image(systemName: "scope")
                    .accessibilityLabel("Fit matching locations")
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.circle)
            .background(.regularMaterial, in: Circle())
            .disabled(model.index == nil)
        }
        .controlSize(.large)
    }

    @ViewBuilder
    private var status: some View {
        if model.isLoading || (model.isRefreshing && model.index == nil) {
            ProgressView("Loading map locations")
                .padding(12)
                .background(.regularMaterial, in: Capsule())
        } else if model.index == nil, let error = model.refreshError ?? model.indexError {
            statusLabel(Text(error))
        } else if model.index == nil {
            #if DEBUG
            if model.network != nil {
                statusLabel(Text("Open Browse Atlas to refresh the catalogue."))
            } else {
                statusLabel(Text("The coordinate catalogue is unavailable in this build."))
            }
            #else
            statusLabel(Text("No coordinate catalogue is cached on this device."))
            #endif
        } else if visiblePoints.isEmpty {
            statusLabel(Text(spotDisplay == .hidden
                ? "Zoom in to show pilgrimage locations."
                : "No matching markers here. Pan or fit the map."))
        }
    }

    private func statusLabel(_ content: Text) -> some View {
        content.font(.footnote)
            .multilineTextAlignment(.center)
            .padding(12)
            .background(.regularMaterial, in: Capsule())
            .allowsHitTesting(false)
    }

    private func updateMarkers(for request: MarkerRequest) async {
        var display = request.viewport.spotDisplay(previous: spotDisplay)
        // An explicit work filter is a deliberate focus; keep a sampled layer visible even when
        // fitting a work whose places span more than the usual regional threshold.
        if display == .hidden, request.filter.workID != nil {
            display = .lowDensity
        }
        spotDisplay = display
        guard display != .hidden else {
            visiblePoints = []
            return
        }
        let points = await model.store.markers(
            in: request.viewport,
            filter: request.filter,
            focused: request.focused,
            display: display
        )
        guard !Task.isCancelled else { return }
        visiblePoints = points
    }

    private var visibleWorkIDs: Set<Int> {
        Set(visiblePoints.map { $0.id.bangumiID })
    }

    private func loadWorkImages(for ids: Set<Int>) async {
        guard !Task.isCancelled else { return }
        workImages = workImages.filter { ids.contains($0.key) }

        let local = await model.media.icons(for: ids)
        guard !Task.isCancelled else { return }
        for (id, icon) in local { workImages[id] = icon.image }

        guard let covers = model.covers else { return }
        for id in ids.sorted() where workImages[id] == nil {
            guard !Task.isCancelled else { return }
            let cover = await covers.cover(for: id)
            guard !Task.isCancelled else { return }
            workImages[id] = cover
        }
    }

    @ViewBuilder
    private func workMarker(for point: AtlasPoint) -> some View {
        if let image = workImages[point.id.bangumiID] {
            Image(decorative: image, scale: 1)
                .resizable()
                .scaledToFill()
        } else {
            Image(systemName: "film")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
        }
    }

    private func markerLabel(for point: AtlasPoint) -> String {
        model.index?.worksByID[point.id.bangumiID]?.title ?? String(localized: "Pilgrimage location")
    }

    private func location(of point: AtlasPoint) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: point.coordinate.latitude, longitude: point.coordinate.longitude)
    }

    private func fitFilter() {
        focusedPoint = nil
        if model.filter == AtlasFilter() {
            position = .region(Self.initialRegion)
        } else if let works = model.index?.works {
            frame(works.filter(model.filter.matches).flatMap(\.points))
        }
    }

    private func frame(_ points: [AtlasPoint]) {
        if points.count == 1, let point = points.first {
            focus(on: point)
        } else if let region = PlaceMapLayout.region(for: points.map({
            PlaceMapLayout.Coordinate(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude)
        })) {
            position = .region(region)
        }
    }

    private func showWorkOnMap(_ work: AtlasWork) {
        panel = nil
        model.filter.workID = work.id
        fitFilter()
    }

    private func showOnMap(_ point: AtlasPoint) {
        panel = nil
        if let workID = model.filter.workID, workID != point.id.bangumiID {
            model.filter.workID = nil
        }
        focus(on: point)
    }

    private func focus(on point: AtlasPoint) {
        focusedPoint = point.id
        position = .camera(MapCamera(centerCoordinate: location(of: point), distance: 500))
    }

    private static var initialViewport: AtlasViewport {
        let northwest = MKMapPoint(CLLocationCoordinate2D(
            latitude: initialRegion.center.latitude + initialRegion.span.latitudeDelta / 2,
            longitude: initialRegion.center.longitude - initialRegion.span.longitudeDelta / 2
        ))
        let southeast = MKMapPoint(CLLocationCoordinate2D(
            latitude: initialRegion.center.latitude - initialRegion.span.latitudeDelta / 2,
            longitude: initialRegion.center.longitude + initialRegion.span.longitudeDelta / 2
        ))
        return AtlasViewport(rect: MKMapRect(x: northwest.x, y: northwest.y, width: southeast.x - northwest.x,
                                            height: southeast.y - northwest.y), cameraDistance: .infinity)
    }
}
