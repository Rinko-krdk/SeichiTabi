import CoreGraphics
import MapKit
import SwiftUI

struct AtlasMapView: View {
    private enum Panel: Identifiable {
        case spot(AtlasPoint)

        var id: String {
            switch self {
            case .spot(let point): "spot-\(point.id.bangumiID)-\(point.id.pointID)"
            }
        }
    }

    private struct MarkerRequest: Equatable {
        let revision: String?
        let viewport: AtlasViewport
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
    @State private var position: MapCameraPosition = .region(initialRegion)
    @State private var viewport = initialViewport
    @State private var visiblePoints: [AtlasPoint] = []
    @State private var workImages: [Int: CGImage] = [:]
    @State private var focusedPoint: AnitabiSourceKey?
    @State private var spotDisplay: AtlasViewport.SpotDisplay = .hidden
    @State private var panel: Panel?
    @State private var previewCamera: MapCamera?
    @State private var previewLevel: AtlasViewport.PreviewLevel?
    @State private var displayedImages: Set<AnitabiSourceKey> = []
    @Namespace private var mapScope

    private var selectedPoint: AnitabiSourceKey? {
        if case .spot(let point) = panel { return point.id }
        return nil
    }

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
        MapReader { proxy in
            atlasMap
                .onMapCameraChange(frequency: model.filter.workID == nil ? .onEnd : .continuous) { context in
                    viewport = AtlasViewport(rect: context.rect, cameraDistance: context.camera.distance)
                    if model.filter.workID != nil {
                        previewCamera = context.camera
                        let level = AtlasViewport.PreviewLevel.level(distance: context.camera.distance, previous: previewLevel)
                        if level != previewLevel { previewLevel = level }
                    }
                }
                .overlay {
                    if let filteredPoints {
                        AtlasPreviewLayer(points: filteredPoints, model: model, proxy: proxy, camera: previewCamera,
                                          level: currentLevel, displayedImages: $displayedImages,
                                          selected: selectedPoint, select: { panel = .spot($0) })
                    }
                }
                .simultaneousGesture(SpatialTapGesture().onEnded { tap in
                    if let point = tappedSpot(at: tap.location, proxy: proxy) { panel = .spot(point) }
                }, isEnabled: model.filter.workID != nil)
        }
        .coordinateSpace(name: "AtlasMap")
        .ignoresSafeArea(edges: .top)
        .overlay(alignment: .bottomTrailing) {
            MapCompass(scope: mapScope)
                .padding(.trailing, 16)
                .safeAreaPadding(.bottom, 12)
        }
        .overlay(alignment: .topLeading) {
            WorkSearch(model: model, onSelectWork: selectWork).padding()
        }
        .overlay(alignment: .bottom) {
            status.padding(.vertical).padding(.horizontal, 64)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { Task { await model.start() } }
        }
        .onChange(of: model.filter.workID) { _, _ in
            previewLevel = nil
        }
        .onChange(of: requestedWorkID, initial: true) { _, workID in
            guard let workID else { return }
            requestedWorkID = nil
            focusedPoint = nil
            model.filter.workID = workID
            if let work = model.index?.worksByID[workID] { frame(work.points) }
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

    private var atlasMap: some View {
        Map(position: $position, scope: mapScope) {
            ForEach(model.filter.workID == nil ? visiblePoints : []) { point in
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
        .mapControls { }
    }

    private var currentLevel: AtlasViewport.PreviewLevel {
        previewLevel ?? .level(distance: viewport.cameraDistance, previous: nil)
    }

    private func tappedSpot(at tap: CGPoint, proxy: MapProxy) -> AtlasPoint? {
        guard let filteredPoints else { return nil }
        // Prefer a direct hit in drawing order, then the nearest small target.
        var nearest: AtlasPoint?
        var bestDistance: CGFloat = 22
        for point in filteredPoints.reversed() {
            guard let anchor = AtlasPreviewLayer.anchor(point, proxy: proxy) else { continue }
            let level = displayedImages.contains(point.id) ? currentLevel : .regional
            let frame = level.frame(at: anchor)
            if frame.contains(tap) { return point }
            let distance = hypot(tap.x - frame.midX, tap.y - frame.midY)
            if distance < bestDistance {
                nearest = point
                bestDistance = distance
            }
        }
        return nearest
    }

    private var filteredPoints: [AtlasPoint]? {
        guard let id = model.filter.workID, let work = model.index?.worksByID[id] else { return nil }
        return viewport.markers(in: [work], filter: model.filter, focused: nil)
    }

    private var markerRequest: MarkerRequest? {
        guard model.filter.workID == nil else { return nil }
        return MarkerRequest(revision: model.index?.revision, viewport: viewport, focused: focusedPoint)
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
                statusLabel(Text("The coordinate catalogue could not be loaded."))
            } else {
                statusLabel(Text("The coordinate catalogue is unavailable in this build."))
            }
            #else
            statusLabel(Text("No coordinate catalogue is cached on this device."))
            #endif
        } else if let workID = model.filter.workID {
            if model.index?.worksByID[workID]?.points.isEmpty != false {
                statusLabel(Text("No spots are available for this work."))
            }
        } else if visiblePoints.isEmpty {
            statusLabel(Text(spotDisplay == .hidden
                ? "Zoom in to show pilgrimage locations."
                : "No matching markers here. Pan or zoom out."))
        }
    }

    private func statusLabel(_ content: Text) -> some View {
        content.font(.footnote)
            .multilineTextAlignment(.center)
            .padding(12)
            .background(.regularMaterial, in: Capsule())
            .allowsHitTesting(false)
    }

    private func updateMarkers(for request: MarkerRequest?) async {
        guard let request else {
            visiblePoints = []
            return
        }
        let display = request.viewport.spotDisplay(previous: spotDisplay)
        spotDisplay = display
        guard display != .hidden else {
            visiblePoints = []
            return
        }
        let points = await model.store.markers(
            in: request.viewport,
            filter: AtlasFilter(),
            focused: request.focused,
            display: display
        )
        guard !Task.isCancelled else { return }
        visiblePoints = points
    }

    private var visibleWorkIDs: Set<Int> {
        guard model.filter.workID == nil else { return [] }
        return Set(visiblePoints.map { $0.id.bangumiID })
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

    private func frame(_ points: [AtlasPoint]) {
        let coordinates = points.map {
            PlaceMapLayout.Coordinate(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude)
        }
        guard let region = PlaceMapLayout.region(for: coordinates) else { return }
        if points.filter({ $0.coordinate.isValid }).count == 1,
           let point = points.first(where: { $0.coordinate.isValid }) {
            focusedPoint = nil
            withAnimation(.easeInOut(duration: 0.6)) {
                position = .camera(MapCamera(centerCoordinate: location(of: point), distance: 7_000))
            }
        } else {
            focusedPoint = nil
            withAnimation(.easeInOut(duration: 0.6)) {
                position = .region(region)
            }
        }
    }

    private func selectWork(_ work: AtlasWork) {
        focusedPoint = nil
        frame(work.points)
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

private extension AtlasViewport.PreviewLevel {
    var size: CGSize {
        switch self {
        case .regional: CGSize(width: 10, height: 10)
        case .city: CGSize(width: 40, height: 30)
        case .street: CGSize(width: 64, height: 48)
        }
    }

    var pointerHeight: CGFloat { self == .regional ? 0 : 4 }

    func frame(at anchor: CGPoint) -> CGRect {
        let height = size.height + pointerHeight
        return CGRect(x: anchor.x - size.width / 2,
                      y: anchor.y - (self == .regional ? height / 2 : height),
                      width: size.width, height: height)
    }
}

// Project each spot independently. MapKit's annotation collision rules never
// participate, and the map underneath continues to own pan and zoom gestures.
private struct AtlasPreviewLayer: View {
    let points: [AtlasPoint]
    let model: AtlasViewModel
    let proxy: MapProxy
    // Camera changes invalidate the projection, including pitch and rotation.
    let camera: MapCamera?
    let level: AtlasViewport.PreviewLevel
    @Binding var displayedImages: Set<AnitabiSourceKey>
    let selected: AnitabiSourceKey?
    let select: (AtlasPoint) -> Void

    static func anchor(_ point: AtlasPoint, proxy: MapProxy) -> CGPoint? {
        guard point.coordinate.isValid else { return nil }
        let coordinate = CLLocationCoordinate2D(latitude: point.coordinate.latitude,
                                              longitude: point.coordinate.longitude)
        return proxy.convert(coordinate, to: .named("AtlasMap"))
    }

    var body: some View {
        GeometryReader { geometry in
            let bounds = CGRect(origin: .zero, size: geometry.size)
            ForEach(points) { point in
                if let anchor = Self.anchor(point, proxy: proxy),
                   level.frame(at: anchor).union(AtlasViewport.PreviewLevel.regional.frame(at: anchor)).intersects(bounds) {
                    AtlasSpotPreview(point: point, model: model, level: level, selected: selected == point.id,
                                     displayedImages: $displayedImages)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Pilgrimage location, \(point.coordinate.atlasLabel)")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { select(point) }
                        .position(anchor)
                        .zIndex(selected == point.id ? 1 : 0)
                }
            }
        }
        .clipped()
        .allowsHitTesting(false)
    }
}

private struct AtlasSpotPreview: View {
    let point: AtlasPoint
    let model: AtlasViewModel
    let level: AtlasViewport.PreviewLevel
    let selected: Bool
    @Binding var displayedImages: Set<AnitabiSourceKey>
    @State private var image: CGImage?
    @State private var loadedRevision: Int?

    var body: some View {
        ZStack {
            if level != .regional, let image {
                thumbnail(image)
                    .offset(y: level.frame(at: .zero).midY)
            } else {
                Circle()
                    .fill(selected ? Color(uiColor: .systemBackground) : Color.accentColor)
                    .overlay(Circle().strokeBorder(border, lineWidth: selected ? 2 : 1))
                    .frame(width: 10, height: 10)
            }
        }
        .onChange(of: image != nil, initial: true) { _, loaded in
            if loaded { displayedImages.insert(point.id) }
            else if displayedImages.contains(point.id) { displayedImages.remove(point.id) }
        }
        .onDisappear {
            if image != nil { displayedImages.remove(point.id) }
        }
        .task(id: level == .regional ? nil : model.detailRevision) {
            let revision = model.detailRevision
            guard level != .regional, loadedRevision != revision else { return }
            do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
            let record = try? await model.store.detail(for: point.id)
            guard !Task.isCancelled else { return }
            let result = await model.spotThumbnail(for: point.id, record: record)
            guard !Task.isCancelled else { return }
            image = result
            if result != nil { loadedRevision = revision }
        }
    }

    private var border: Color {
        selected ? .accentColor : Color(uiColor: .systemBackground)
    }

    private func thumbnail(_ image: CGImage) -> some View {
        let shape = RoundedRectangle(cornerRadius: level == .city ? 4 : 6)
        let height = level.pointerHeight
        return VStack(spacing: 0) {
            Image(decorative: image, scale: 1)
                .resizable()
                .scaledToFill()
                .frame(width: level.size.width, height: level.size.height)
                .clipShape(shape)
                .overlay(shape.strokeBorder(border, lineWidth: selected ? 2 : 1))
            Path { path in
                path.move(to: .zero)
                path.addLine(to: CGPoint(x: 2 * height, y: 0))
                path.addLine(to: CGPoint(x: height, y: height))
                path.closeSubpath()
            }
            .fill(border)
            .frame(width: 2 * height, height: height)
        }
    }
}
