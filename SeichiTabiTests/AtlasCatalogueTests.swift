import Foundation
import MapKit
import Observation
import Testing
@testable import SeichiTabi

struct AtlasCatalogueTests {
    @Test @MainActor func workFavoritesPersistAndIntersectSearchByID() async throws {
        let suite = "AnimeFavorites-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let fixture = try AtlasFixture()
        defer { fixture.cleanUp() }
        let store = AtlasCatalogueStore(directory: fixture.cache, bundledIndexURL: fixture.index)
        let model = AtlasViewModel(store: store, network: nil, defaults: defaults)
        await model.loadIndex()
        #expect(model.animeWorks(matching: "", favoritesOnly: true).isEmpty)
        model.toggleFavoriteWork(22759)
        #expect(model.favoriteWorkIDs == [22759])
        #expect(model.animeWorks(matching: " 花开伊吕波 ", favoritesOnly: true).map(\.id) == [22759])
        #expect(model.animeWorks(matching: "unmatched", favoritesOnly: true).isEmpty)
        #expect(model.animeWorks(matching: "", favoritesOnly: false).count == 2)
        model.toggleFavoriteWork(49892)
        let restored = AtlasViewModel(store: store, network: nil,
                                      defaults: try #require(UserDefaults(suiteName: suite)))
        await restored.loadIndex()
        #expect(restored.favoriteWorkIDs == [22759, 49892])
        await confirmation("Detail toggle invalidates the filtered work list") { changed in
            withObservationTracking {
                _ = restored.animeWorks(matching: "", favoritesOnly: true)
            } onChange: {
                changed()
            }
            restored.toggleFavoriteWork(22759)
        }
        #expect(restored.animeWorks(matching: "", favoritesOnly: true).map(\.id) == [49892])
        restored.toggleFavoriteWork(49892)
        #expect(restored.animeWorks(matching: "", favoritesOnly: true).isEmpty)
        #expect(AtlasViewModel(store: store, network: nil, defaults: defaults).favoriteWorkIDs.isEmpty)
    }

    @Test func indexAndDetailsJoinByCompositeIdentityAndFallBackWithoutDetails() async throws {
        let fixture = try AtlasFixture()
        defer { fixture.cleanUp() }

        let store = AtlasCatalogueStore(directory: fixture.cache)
        let index = try await store.importIndex(from: fixture.index)
        let first = try #require(index.worksByID[22759]?.points.first)
        let second = try #require(index.worksByID[49892]?.points.first)
        #expect(index.pointCount == 2)
        #expect(first.id.pointID == second.id.pointID)
        #expect(first.id != second.id)
        #expect(try await store.detail(for: first.id) == nil)

        #expect(try await store.importDetails(from: fixture.details) == 1)
        let detail = try #require(await store.detail(for: first.id))
        #expect(detail.name == "Regional station")
        #expect(detail.episode == "2A")
        #expect(detail.timecode == "67")
        #expect(detail.credit == "Example contributor")
        #expect(detail.originURL?.host == "example.com")
        #expect(try await store.detail(for: second.id) == nil)
    }

    @Test @MainActor func browseSearchUsesTheCatalogueLoadedOnStartup() async throws {
        let fixture = try AtlasFixture()
        defer { fixture.cleanUp() }
        let store = AtlasCatalogueStore(directory: fixture.cache, bundledIndexURL: fixture.index)
        let model = AtlasViewModel(store: store, network: nil)

        await model.loadIndex()
        let index = try #require(model.index)
        #expect(!model.isLoading && model.indexError == nil)
        #expect(AtlasFilter().search(index.works, query: " 花开伊吕波 ").map(\.id) == [22759])
        #expect(AtlasFilter().search(index.works, query: "").count == 2)
        #expect(AtlasFilter(workID: 49892).search(index.works, query: "花咲くいろは").map(\.id) == [49892])
    }

    @Test func cacheReopensAndKeepsLastGoodFilesAndDetailsUseTheirOwnRevision() async throws {
        let fixture = try AtlasFixture()
        defer { fixture.cleanUp() }
        let store = AtlasCatalogueStore(directory: fixture.cache)

        let original = try await store.importIndex(from: fixture.index)
        let point = try #require(original.worksByID[22759]?.points.first)
        _ = try await store.importDetails(from: fixture.details)

        // Invalid coordinate and duplicate point both fail before replacing the cached index.
        for coordinates in [
            ["shared", 91, 136, 10] as [Any],
            ["shared", 36, 136, 10, "shared", 36.1, 136, 11] as [Any]
        ] {
            try fixture.writeIndex(coordinates: coordinates)
            await #expect(throws: AtlasCatalogueStore.LoadError.self) { try await store.importIndex(from: fixture.index) }
        }
        try Data("[]".utf8).write(to: fixture.details)
        await #expect(throws: AtlasCatalogueStore.LoadError.self) { try await store.importDetails(from: fixture.details) }
        try FileManager.default.removeItem(at: fixture.index)
        try FileManager.default.removeItem(at: fixture.details)

        let reopened = AtlasCatalogueStore(directory: fixture.cache)
        #expect(try await reopened.loadIndex()?.revision == original.revision)
        #expect(try await reopened.detail(for: point.id)?.name == "Regional station")

        try fixture.writeIndex(coordinates: ["shared", 36.5, 136, 10], modified: 2)
        let replacement = try await reopened.importIndex(from: fixture.index)
        #expect(replacement.revision != original.revision)
        #expect(try await reopened.detail(for: point.id) == nil)

        try Data("corrupt cache".utf8).write(to: fixture.cache.appendingPathComponent("index.json"))
        let recovered = AtlasCatalogueStore(directory: fixture.cache)
        await #expect(throws: AtlasCatalogueStore.LoadError.self) { try await recovered.loadIndex() }
        #expect(try await recovered.importIndex(from: fixture.index).revision == replacement.revision)
    }

    @Test func bundledIndexRecoversFromCorruptCacheAndKeepsValidImportsFirst() async throws {
        let fixture = try AtlasFixture()
        defer { fixture.cleanUp() }
        let cacheFile = fixture.cache.appendingPathComponent("index.json")
        let writer = AtlasCatalogueStore(directory: fixture.cache)
        let imported = try await writer.importIndex(from: fixture.index)
        try fixture.writeIndex(coordinates: ["shared", 36.5, 136, 10], modified: 2)

        let withCache = AtlasCatalogueStore(directory: fixture.cache, bundledIndexURL: fixture.index)
        #expect(try await withCache.loadIndex()?.revision == imported.revision)

        let corrupt = Data("bad cache".utf8)
        try corrupt.write(to: cacheFile)
        let recovered = AtlasCatalogueStore(directory: fixture.cache, bundledIndexURL: fixture.index)
        #expect(try await recovered.loadIndex()?.modified == 2)
        #expect(try Data(contentsOf: cacheFile) != corrupt)
        let withoutBundle = AtlasCatalogueStore(directory: fixture.cache)
        #expect(try await withoutBundle.loadIndex()?.modified == 2)
    }

    @Test func viewportCoversSparseAreasAndShowsMoreAsYouZoom() throws {
        let center = MKMapRect.world.height / 2
        let rect = MKMapRect(x: center, y: center, width: 8_000, height: 12_000)
        var points: [AtlasPoint] = []
        for row in 0..<12 {
            for column in 0..<8 {
                points.append(try point("cell-\(row)-\(column)", x: center + 500 + Double(column * 1_000),
                                        y: center + 500 + Double(row * 1_000), priority: 1))
            }
        }
        let lowerPriority = try point("lower", x: center + 550, y: center + 550, priority: 0)
        let outside = try point("outside", x: center + 20_000, y: center + 500, priority: 999)
        let work = AtlasWork(id: 22759, title: "Example", localizedTitle: nil, points: points + [lowerPriority, outside])
        let far = AtlasViewport(rect: rect, cameraDistance: 500_000).markers(in: [work], filter: AtlasFilter())
        let close = AtlasViewport(rect: rect, cameraDistance: 5_000).markers(in: [work], filter: AtlasFilter())

        let filtered = AtlasViewport(rect: rect, cameraDistance: 500_000)
            .markers(in: [work], filter: AtlasFilter(workID: work.id), display: .hidden)
        #expect(filtered.map(\.id) == work.points.map(\.id))
        #expect(far.count == 12 && close.count == 96)
        #expect(far.contains { $0.id.pointID.hasPrefix("cell-9-") })
        #expect(!close.contains { $0.id == outside.id })
        #expect(!close.contains { $0.id == lowerPriority.id })
        #expect(AtlasViewport(rect: rect, cameraDistance: 5_000)
            .markers(in: [work], filter: AtlasFilter(workID: 49892)).isEmpty)
    }

    @Test func filteredPreviewZoomKeepsItsLevelNearThresholds() {
        typealias Level = AtlasViewport.PreviewLevel
        #expect(Level.level(distance: .infinity, previous: nil) == .regional)
        #expect(Level.level(distance: 26_000, previous: nil) == .regional)
        #expect(Level.level(distance: 24_000, previous: nil) == .city)
        #expect(Level.level(distance: 2_000, previous: nil) == .street)
        #expect(Level.level(distance: 24_000, previous: .regional) == .regional)
        #expect(Level.level(distance: 26_000, previous: .city) == .city)
        #expect(Level.level(distance: 2_400, previous: .city) == .city)
        #expect(Level.level(distance: 2_600, previous: .street) == .street)
        #expect(Level.level(distance: 1_000, previous: .regional) == .street)
        #expect(Level.level(distance: 50_000, previous: .street) == .regional)
    }

    @Test func spotDisplayHidesCountryScaleAndUsesHysteresis() {
        #expect(AtlasViewport.spotDisplay(forVisibleSpanMeters: 250_000, previous: nil) == .hidden)
        #expect(AtlasViewport.spotDisplay(forVisibleSpanMeters: 100_000, previous: nil) == .lowDensity)
        #expect(AtlasViewport.spotDisplay(forVisibleSpanMeters: 40_000, previous: nil) == .normal)

        // Hidden only returns once the view is inside the re-show threshold.
        #expect(AtlasViewport.spotDisplay(forVisibleSpanMeters: 195_000, previous: .hidden) == .hidden)
        #expect(AtlasViewport.spotDisplay(forVisibleSpanMeters: 180_000, previous: .hidden) == .lowDensity)
        #expect(AtlasViewport.spotDisplay(forVisibleSpanMeters: 40_000, previous: .hidden) == .normal)

        // Normal remains until the wider threshold, then drops to low density.
        #expect(AtlasViewport.spotDisplay(forVisibleSpanMeters: 50_000, previous: .normal) == .normal)
        #expect(AtlasViewport.spotDisplay(forVisibleSpanMeters: 60_000, previous: .normal) == .lowDensity)
        #expect(AtlasViewport.spotDisplay(forVisibleSpanMeters: 40_000, previous: .lowDensity) == .normal)
        #expect(AtlasViewport.spotDisplay(forVisibleSpanMeters: 210_000, previous: .lowDensity) == .hidden)
    }

    @Test func visibleSpanIsGeographicAndHiddenDisplayReturnsNoMarkers() throws {
        let center = CLLocationCoordinate2D(latitude: 36, longitude: 138)
        let mapPoint = MKMapPoint(center)
        let width = 100_000 / MKMetersPerMapPointAtLatitude(center.latitude)
        let viewport = AtlasViewport(
            rect: MKMapRect(x: mapPoint.x, y: mapPoint.y, width: width, height: width / 2),
            cameraDistance: 0
        )
        #expect(abs(viewport.visibleSpanMeters - 100_000) < 1_000)

        let work = AtlasWork(id: 22759, title: "Example", localizedTitle: nil,
                             points: [try point("p", x: mapPoint.x, y: mapPoint.y, priority: 1)])
        #expect(viewport.markers(in: [work], filter: AtlasFilter(), display: .hidden).isEmpty)
    }

    @Test func viewportWrapsAcrossTheDateLine() throws {
        let edge = MKMapRect.world.width
        let equator = MKMapRect.world.height / 2
        let rect = MKMapRect(x: edge - 1_000, y: equator, width: 2_000, height: 1_000)
        let east = try point("east", x: edge - 500, y: equator + 500, priority: 1)
        let west = try point("west", x: 500, y: equator + 500, priority: 1)
        let other = try point("other", x: 5_000, y: equator + 500, priority: 1)
        let work = AtlasWork(id: 22759, title: "Example", localizedTitle: nil, points: [east, west, other])
        let result = AtlasViewport(rect: rect, cameraDistance: 1_000)
            .markers(in: [work], filter: AtlasFilter())
        #expect(Set(result.map(\.id)) == [east.id, west.id])
    }

    #if os(macOS)
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SEICHITABI_ATLAS_LOCAL_SAMPLES"] == "1"))
    @MainActor
    func realLocalSamplesLoadAllPointsAndJoinEveryDetail() async throws {
        let fixture = try AtlasFixture()
        defer { fixture.cleanUp() }
        let home = FileManager.default.homeDirectoryForCurrentUser
        let store = AtlasCatalogueStore(directory: fixture.cache,
                                        bundledIndexURL: home.appendingPathComponent("anitabi-index.json"))
        let model = AtlasViewModel(store: store, network: nil)
        await model.start()
        let index = try #require(model.index)
        let reopened = AtlasCatalogueStore(directory: fixture.cache)
        #expect(try await reopened.loadIndex()?.revision == index.revision)
        #expect(index.works.count == 1_585)
        #expect(index.pointCount == 54_001)
        let points = index.works.flatMap(\.points)
        #expect(Set(points.map(\.id)).count == points.count)
        #expect(Set(points.map { $0.id.pointID }).count == 53_997)
        #expect(try await store.importDetails(from: home.appendingPathComponent("anitabi-detail-sample.json")) == 20_060)
        let known = try #require(index.works.first?.points.first)
        #expect(try await store.detail(for: known.id) != nil)
        let excludedWork = try #require(index.works.dropFirst(250).first { !$0.points.isEmpty })
        let excludedPoint = try #require(excludedWork.points.first)
        #expect(try await store.detail(for: excludedPoint.id) == nil)
        let japan = MKMapPoint(CLLocationCoordinate2D(latitude: 36.5, longitude: 137))
        let viewport = AtlasViewport(rect: MKMapRect(x: japan.x - 3_000_000, y: japan.y - 3_000_000,
                                                     width: 6_000_000, height: 6_000_000), cameraDistance: 500_000)
        let pins = await store.markers(in: viewport, filter: AtlasFilter())
        #expect(!pins.isEmpty)
        #expect(pins.count <= 12)
    }
    #endif

    private func point(_ id: String, x: Double, y: Double, priority: Int) throws -> AtlasPoint {
        let coordinate = MKMapPoint(x: x, y: y).coordinate
        return AtlasPoint(id: try #require(AnitabiSourceKey(bangumiID: 22759, pointID: id)),
                          coordinate: SpotCoordinate(latitude: coordinate.latitude, longitude: coordinate.longitude),
                          priority: priority)
    }
}

private struct AtlasFixture {
    let directory: URL
    var cache: URL { directory.appendingPathComponent("Cache") }
    var index: URL { directory.appendingPathComponent("index.json") }
    var details: URL { directory.appendingPathComponent("details.json") }

    init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try writeIndex(coordinates: ["shared", 36, 136, 10])
        let row: [Any] = [
            "shared", "Regional station", "", 0, "", 123, "", "", "2A", "67",
            "Near the street", "Example contributor", "https://example.com/place", "", 0
        ]
        let cell: [Any] = [22759, "", [row], 1]
        try JSONSerialization.data(withJSONObject: [cell]).write(to: details)
    }

    func writeIndex(coordinates: [Any], modified: Int = 1) throws {
        let work: [Any] = [22759, "花开伊吕波", 0, "花咲くいろは", 0, 0, 0, 0, 0, 0, 0, 0, coordinates]
        let movie: [Any] = [49892, 0, 0, "花咲くいろは HOME SWEET HOME", 0, 0, 0, 0, 0, 0, 0, 0, ["shared", 37, 137, 1]]
        let body: [Any] = [[work, movie], 250, modified]
        try JSONSerialization.data(withJSONObject: body).write(to: index)
    }

    func cleanUp() {
        try? FileManager.default.removeItem(at: directory)
    }
}

struct AtlasNetworkTests {
    private let primary = URL(string: "https://primary.example")!
    private let mirror = URL(string: "https://mirror.example")!
    private let now = Date(timeIntervalSince1970: 10_000)

    @Test func staticCatalogueAndOptionalAssetsRequireExplicitOptIn() {
        #expect(AnitabiAtlasClient.authorizedPreview(environment: [:]) == nil)
        let primaryOnly = AnitabiAtlasClient.authorizedPreview(environment: [
            "SEICHITABI_ATLAS_STATIC_AUTHORIZED": "1"
        ])
        #if DEBUG
        #expect(primaryOnly?.origins.map(\.host) == ["ww.anitabi.cn"])
        #expect(primaryOnly?.allowsScreenshots == false)
        let optedIn = AnitabiAtlasClient.authorizedPreview(environment: [
            "SEICHITABI_ATLAS_STATIC_AUTHORIZED": "1",
            "SEICHITABI_ATLAS_MIRROR_AUTHORIZED": "1",
            "SEICHITABI_ATLAS_SCREENSHOTS_AUTHORIZED": "1"
        ])
        #expect(optedIn?.origins.map(\.host) == ["ww.anitabi.cn", "w.junreimap.com"])
        #expect(optedIn?.allowsScreenshots == true)
        #else
        #expect(primaryOnly == nil)
        #endif
    }

    @Test func indexStartsFromCacheAndRevalidatesWithETagAfter24Hours() async throws {
        let fixture = try AtlasFixture()
        defer { fixture.cleanUp() }
        let data = try Data(contentsOf: fixture.index)
        let transport = AtlasTransport([.init(data: data, status: 200, etag: "\"index\""),
                                        .init(data: Data(), status: 304, etag: nil)])
        let client = AnitabiAtlasClient(origins: [primary], allowsScreenshots: false, send: { try await transport.send($0) })
        let store = AtlasCatalogueStore(directory: fixture.cache)
        let initial = try await store.refreshIndex(using: client, force: false, now: now)
        let reopened = AtlasCatalogueStore(directory: fixture.cache)
        #expect(try await reopened.loadIndex()?.revision == initial.index.revision)

        let fresh = try await reopened.refreshIndex(using: client, force: false, now: now.addingTimeInterval(86_399))
        #expect(fresh.index.revision == initial.index.revision)
        #expect(await transport.requests.count == 1)

        _ = try await reopened.refreshIndex(using: client, force: false, now: now.addingTimeInterval(86_400))
        let requests = await transport.requests
        #expect(requests.map { $0.url?.path } == ["/d/g.json", "/d/g.json"])
        #expect(requests.map { $0.value(forHTTPHeaderField: "If-None-Match") } == [nil, "\"index\""])
    }

    @Test func malformedOrOlderIndexPreservesCacheAndMirrorReceivesItsOwnValidator() async throws {
        let fixture = try AtlasFixture()
        defer { fixture.cleanUp() }
        let original = try Data(contentsOf: fixture.index)
        try fixture.writeIndex(coordinates: ["shared", 36, 136, 10], modified: 2)
        let newer = try Data(contentsOf: fixture.index)
        let transport = AtlasTransport([
            .init(data: newer, status: 200, etag: "\"primary\""),
            .init(data: Data("corrupt".utf8), status: 200, etag: "\"bad\""),
            .init(data: newer, status: 200, etag: "\"mirror\""),
            .init(data: original, status: 200, etag: nil),
            .init(data: Data(), status: 503, etag: nil)
        ])
        let client = AnitabiAtlasClient(origins: [primary, mirror], allowsScreenshots: false,
                                        send: { try await transport.send($0) })
        let store = AtlasCatalogueStore(directory: fixture.cache)
        let first = try await store.refreshIndex(using: client, force: false, now: now)
        let fallback = try await store.refreshIndex(using: client, force: true, now: now)
        #expect(fallback.origin == mirror)
        await #expect(throws: AnitabiAtlasClient.FetchError.self) {
            try await store.refreshIndex(using: client, force: true, now: now)
        }

        let reopened = AtlasCatalogueStore(directory: fixture.cache)
        #expect(try await reopened.loadIndex()?.revision == first.index.revision)
        let requests = await transport.requests
        #expect(requests.map { $0.value(forHTTPHeaderField: "If-None-Match") }
                == [nil, "\"primary\"", nil, nil, "\"mirror\""])
    }

    @Test func partialDetailFailuresRetainEarlierShardsAcrossIndexRevisions() async throws {
        let fixture = try AtlasFixture()
        defer { fixture.cleanUp() }
        let original = try Data(contentsOf: fixture.index)
        let detail = try Data(contentsOf: fixture.details)
        try fixture.writeIndex(coordinates: ["shared", 36.5, 136, 10], modified: 2)
        let updated = try Data(contentsOf: fixture.index)
        let transport = AtlasTransport([
            .init(data: original, status: 200, etag: nil),
            .init(data: detail, status: 200, etag: "\"shard\""),
            .init(data: updated, status: 200, etag: nil),
            .init(data: Data("bad JSON".utf8), status: 200, etag: "\"bad\""),
            .init(data: Data(), status: 503, etag: nil),
            .init(data: Data(), status: 304, etag: nil)
        ])
        let client = AnitabiAtlasClient(origins: [primary], allowsScreenshots: false, send: { try await transport.send($0) })
        let store = AtlasCatalogueStore(directory: fixture.cache)
        let first = try await store.refreshIndex(using: client, force: false, now: now)
        let point = try #require(first.index.works.first?.points.first)
        #expect(try await store.detail(for: point.id) == nil)
        #expect(try await store.refreshShard(0, using: client, origin: primary, revision: first.index.revision,
                                             force: false, now: now))
        #expect(try await store.detail(for: point.id)?.name == "Regional station")

        let next = try await store.refreshIndex(using: client, force: true, now: now)
        await #expect(throws: AtlasCatalogueStore.LoadError.self) {
            try await store.refreshShard(0, using: client, origin: primary, revision: next.index.revision,
                                         force: false, now: now)
        }
        await #expect(throws: AnitabiAtlasClient.FetchError.self) {
            try await store.refreshShard(1, using: client, origin: primary, revision: next.index.revision,
                                         force: false, now: now)
        }
        let reopened = AtlasCatalogueStore(directory: fixture.cache)
        #expect(try await reopened.detail(for: point.id)?.name == "Regional station")
        #expect(try await reopened.refreshShard(0, using: client, origin: primary, revision: next.index.revision,
                                                force: false, now: now) == false)
        let requests = await transport.requests
        #expect(requests.last?.value(forHTTPHeaderField: "If-None-Match") == "\"shard\"")
    }

    @Test @MainActor func startupPublishesCoordinatesBeforeRequestingDetails() async throws {
        let fixture = try AtlasFixture()
        defer { fixture.cleanUp() }
        let indexData = try Data(contentsOf: fixture.index)
        let detailData = try Data(contentsOf: fixture.details)
        let observation = AtlasStartupObservation()
        let client = AnitabiAtlasClient(origins: [primary], allowsScreenshots: false) { request in
            if request.url?.lastPathComponent == "g.json" {
                return .init(data: indexData, status: 200, etag: nil)
            }
            await observation.recordDetailRequest()
            return .init(data: detailData, status: 200, etag: nil)
        }
        let model = AtlasViewModel(store: AtlasCatalogueStore(directory: fixture.cache), network: client)
        observation.model = model
        await model.start()
        #expect(observation.pointCounts == Array(repeating: 2, count: 7))
        #expect(model.refreshError == nil)
    }

    @Test func screenshotRequiresSeparateAuthorizationAndIsRequestedOnlyOnDemand() async throws {
        let image = Data([1, 2, 3])
        let transport = AtlasTransport([.init(data: image, status: 200, etag: nil, contentType: "image/jpeg")])
        let disabled = AnitabiAtlasClient(origins: [primary], allowsScreenshots: false, send: { try await transport.send($0) })
        let enabled = AnitabiAtlasClient(origins: [primary], allowsScreenshots: true, send: { try await transport.send($0) })
        func detail(_ reference: String, credit: String? = "Example", contributorID: String? = nil,
                    originURL: URL? = nil) -> AtlasSpotDetail {
            AtlasSpotDetail(name: nil, localizedName: nil, episode: nil, timecode: nil, note: nil, credit: credit,
                           originURL: originURL, contributorID: contributorID, imageReference: reference, catalogueOrigin: primary)
        }
        let valid = detail("/images/user/scene.jpg")
        #expect(disabled.screenshotURL(for: valid) == nil)
        #expect(enabled.screenshotURL(for: detail("https://other.example/images/scene.jpg")) == nil)
        #expect(enabled.screenshotURL(for: detail("/images/../elsewhere.jpg")) == nil)
        #expect(enabled.screenshotURL(for: detail("/images/user/scene.jpg", credit: nil)) == nil)
        #expect(enabled.screenshotURL(for: detail("/images/user/scene.jpg", credit: " ", contributorID: " ")) == nil)
        let source = URL(string: "https://example.com/credits")
        let byContributor = detail("/images/user/scene.jpg", credit: nil, contributorID: "123", originURL: source)
        #expect(enabled.screenshotURL(for: byContributor)?.host == primary.host)
        #expect(byContributor.sourceLink == source)
        #expect(detail("/images/user/scene.jpg", originURL: URL(string: "http://example.com/credits")).sourceLink == nil)
        await #expect(throws: AnitabiAtlasClient.FetchError.self) { try await disabled.screenshot(for: valid) }
        #expect(await transport.requests.isEmpty)
        #expect(try await enabled.screenshot(for: valid) == image)
        #expect(await transport.requests.count == 1)
    }
}

private actor AtlasTransport {
    let responses: [AnitabiAtlasClient.Response]
    private(set) var requests: [URLRequest] = []

    init(_ responses: [AnitabiAtlasClient.Response]) { self.responses = responses }

    func send(_ request: URLRequest) throws -> AnitabiAtlasClient.Response {
        let offset = requests.count
        requests.append(request)
        guard offset < responses.count else { throw URLError(.badServerResponse) }
        return responses[offset]
    }
}

@MainActor
private final class AtlasStartupObservation {
    weak var model: AtlasViewModel?
    private(set) var pointCounts: [Int] = []

    func recordDetailRequest() { pointCounts.append(model?.index?.pointCount ?? 0) }
}

struct AtlasEnrichmentTests {
    @Test func optionalLocalMediaUsesCompositeIdentityAndKeepsCreditWithDecodedImages() async throws {
        let fixture = try AtlasFixture()
        defer { fixture.cleanUp() }
        let directory = fixture.directory.appendingPathComponent("AtlasLocalMedia.bundle")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let image = try #require(Data(base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGOQrHgIAAIgAXPH1/6VAAAAAElFTkSuQmCC"))
        try image.write(to: directory.appendingPathComponent("spot.png"))
        try Data("bad image".utf8).write(to: directory.appendingPathComponent("broken.png"))
        let json = """
        {
          "icons": [
            {"bangumiID":22759,"asset":{"file":"spot.png","credit":"Icon Artist","source":"Own artwork"}},
            {"bangumiID":49892,"asset":{"file":"spot.png","credit":" ","source":"Unknown"}}
          ],
          "screenshots": [
            {"bangumiID":22759,"pointID":"shared","asset":{"file":"spot.png","credit":"Photo Artist","source":"Local archive"}},
            {"bangumiID":49892,"pointID":"shared","asset":{"file":"../spot.png","credit":"Wrong path","source":"Local"}},
            {"bangumiID":22759,"pointID":"broken","asset":{"file":"broken.png","credit":"Valid credit","source":"Local"}}
          ]
        }
        """
        try Data(json.utf8).write(to: directory.appendingPathComponent("manifest.json"))
        try image.write(to: fixture.directory.appendingPathComponent("spot.png"))

        let media = AtlasLocalMedia(directory: directory)
        let icons = await media.icons(for: [22759, 49892, 0])
        #expect(Set(icons.keys) == [22759])
        #expect(icons[22759]?.credit == "Icon Artist")
        #expect(icons[22759]?.image.width == 1)
        #expect(await media.icons(for: [22759])[22759]?.image === icons[22759]?.image)

        let correct = try point("shared", longitude: 136)
        let other = try point("shared", workID: 49892, longitude: 136)
        let broken = try point("broken", longitude: 136)
        let missing = try point("missing", longitude: 136)
        let preview = try #require(await media.localPreview(for: correct.id, maxPixels: 224))
        #expect(await media.localPreview(for: correct.id, maxPixels: 224) === preview)
        #expect(await media.localPreview(for: broken.id, maxPixels: 224) == nil)
        #expect(await media.localPreview(for: other.id, maxPixels: 224) == nil)
        #expect(await media.screenshotData(for: correct.id)?.data == image)

        let screenshot = try #require(await media.screenshot(for: correct.id))
        #expect(screenshot.credit == "Photo Artist" && screenshot.source == "Local archive")
        #expect(screenshot.image.height == 1)
        #expect(await media.screenshot(for: other.id) == nil)
        #expect(await media.screenshot(for: broken.id) == nil)
        #expect(await media.screenshot(for: missing.id) == nil)
        #expect(await AtlasLocalMedia(directory: nil).icons(for: [22759]).isEmpty)
    }

    private func point(_ id: String, workID: Int = 22759, longitude: Double) throws -> AtlasPoint {
        AtlasPoint(id: try #require(AnitabiSourceKey(bangumiID: workID, pointID: id)),
                   coordinate: SpotCoordinate(latitude: 36, longitude: longitude), priority: 1)
    }
}

struct AtlasCoverTests {
    @Test func coverRequestsUseSmallBangumiImagesAndCacheByWork() async throws {
        let png = try #require(Data(base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGOQrHgIAAIgAXPH1/6VAAAAAElFTkSuQmCC"))
        let transport = CoverTransport([
            .init(status: 302, headers: ["Location": "https://lain.bgm.tv/r/200/pic/cover/l/sample.jpg"]),
            .init(data: png, status: 200, headers: ["Content-Type": "image/png"])
        ])
        let fixture = try AtlasFixture()
        defer { fixture.cleanUp() }
        let covers = AtlasWorkCovers(send: { try await transport.send($0) }, directory: fixture.cache)

        let first = try #require(await covers.cover(for: 22759))
        #expect(await covers.cover(for: 22759) === first)
        let requests = await transport.requests
        #expect(requests.map { $0.url?.absoluteString } == [
            "https://api.bgm.tv/v0/subjects/22759/image?type=small",
            "https://lain.bgm.tv/r/200/pic/cover/l/sample.jpg"
        ])
        #expect(requests.allSatisfy { $0.value(forHTTPHeaderField: "User-Agent") == AppProject.userAgent })
    }

    @Test func diskCacheReusesCoverAfterRestartWithoutNetwork() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "AtlasCovers-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let png = try #require(Self.png)
        let transport = CoverTransport([
            .init(status: 302, headers: ["Location": "https://lain.bgm.tv/r/200/pic/cover/l/sample.jpg"]),
            .init(data: png, status: 200, headers: ["Content-Type": "image/png"])
        ])
        let first = AtlasWorkCovers(send: { try await transport.send($0) }, directory: directory)
        _ = try #require(await first.cover(for: 22759))
        #expect(await transport.requests.count == 2)

        // A new actor has an empty NSCache and a transport that would fail if it were called.
        let empty = CoverTransport([])
        let restarted = AtlasWorkCovers(send: { try await empty.send($0) }, directory: directory)
        let reloaded = try #require(await restarted.cover(for: 22759))
        #expect(reloaded.width == 1 && reloaded.height == 1)
        #expect(await empty.requests.isEmpty)
    }

    @Test func corruptDiskCacheFallsBackToNetwork() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "AtlasCovers-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try Data("not an image".utf8).write(to: directory.appending(path: "22759.jpg"))

        let png = try #require(Self.png)
        let transport = CoverTransport([
            .init(status: 302, headers: ["Location": "https://lain.bgm.tv/r/200/pic/cover/l/sample.jpg"]),
            .init(data: png, status: 200, headers: ["Content-Type": "image/png"])
        ])
        let covers = AtlasWorkCovers(send: { try await transport.send($0) }, directory: directory)
        _ = try #require(await covers.cover(for: 22759))
        #expect(await transport.requests.count == 2)
    }

    @Test func concurrentCoverRequestsForSameWorkDownloadOnce() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "AtlasCovers-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let png = try #require(Self.png)
        let transport = CountingCoverTransport(png: png)
        let covers = AtlasWorkCovers(send: { try await transport.send($0) }, directory: directory)

        async let first = covers.cover(for: 22759)
        async let second = covers.cover(for: 22759)
        let a = try #require(await first)
        let b = try #require(await second)
        #expect(a === b)
        #expect(await transport.requests == 2)
    }

    private static let png = Data(base64Encoded:
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGOQrHgIAAIgAXPH1/6VAAAAAElFTkSuQmCC")

    @Test func missingAndUnexpectedCoverRedirectsDoNotFetchImagesAndRateLimitPausesRequests() async {
        let transport = CoverTransport([
            .init(status: 302, headers: ["Location": "https://lain.bgm.tv/img/no_icon_subject.png"]),
            .init(status: 302, headers: ["Location": "https://other.example/pic/cover/image.jpg"]),
            .init(status: 429, headers: ["Retry-After": "120"]),
            .init(status: 404)
        ])
        let covers = AtlasWorkCovers { try await transport.send($0) }
        let now = Date(timeIntervalSince1970: 10_000)

        #expect(await covers.cover(for: 1, now: now) == nil)
        #expect(await covers.cover(for: 1, now: now) == nil)
        #expect(await covers.cover(for: 2, now: now) == nil)
        #expect(await covers.cover(for: 3, now: now) == nil)
        #expect(await covers.cover(for: 4, now: now.addingTimeInterval(119)) == nil)
        #expect(await transport.requests.count == 3)
        #expect(await covers.cover(for: 4, now: now.addingTimeInterval(120)) == nil)
        let requests = await transport.requests
        #expect(requests.count == 4 && requests.allSatisfy { $0.url?.host == "api.bgm.tv" })
    }
}

private actor CountingCoverTransport {
    private(set) var requests = 0
    private let png: Data

    init(png: Data) { self.png = png }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests += 1
        try? await Task.sleep(for: .milliseconds(20))
        guard let url = request.url else { throw URLError(.badServerResponse) }
        if url.host == "api.bgm.tv" {
            let response = HTTPURLResponse(url: url, statusCode: 302, httpVersion: nil,
                                           headerFields: ["Location": "https://lain.bgm.tv/r/200/pic/cover/l/sample.jpg"])
            return (Data(), try #require(response))
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                                       headerFields: ["Content-Type": "image/png"])
        return (png, try #require(response))
    }
}

private actor CoverTransport {
    struct Reply: Sendable {
        var data = Data()
        let status: Int
        var headers: [String: String] = [:]
    }

    private let replies: [Reply]
    private(set) var requests: [URLRequest] = []

    init(_ replies: [Reply]) { self.replies = replies }

    func send(_ request: URLRequest) throws -> (Data, HTTPURLResponse) {
        let offset = requests.count
        requests.append(request)
        guard replies.indices.contains(offset), let url = request.url else { throw URLError(.badServerResponse) }
        let reply = replies[offset]
        guard let response = HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: nil,
                                              headerFields: reply.headers) else { throw URLError(.badServerResponse) }
        return (reply.data, response)
    }
}

struct AtlasPublicScreenshotTests {
    @Test @MainActor func previewLookupBacksOffWithoutBlockingExplicitDetailLookup() async throws {
        var requests = 0
        let service = AtlasPublicScreenshots { _ in
            requests += 1
            throw URLError(.notConnectedToInternet)
        }
        let first = try #require(AnitabiSourceKey(bangumiID: 22759, pointID: "first"))
        let second = try #require(AnitabiSourceKey(bangumiID: 22759, pointID: "second"))
        #expect(await service.previewReference(for: first) == nil)
        #expect(await service.previewReference(for: second) == nil)
        #expect(requests == 1)
        _ = try? await service.reference(for: second)
        #expect(requests == 2)
    }

    @Test func thumbnailSurvivesOfflineRestartAndIsScopedToSpotAndReference() async throws {
        let fixture = try AtlasFixture()
        defer { fixture.cleanUp() }
        let directory = fixture.directory.appending(path: "Thumbnails")
        let media = AtlasLocalMedia(directory: nil, previewDirectory: directory)
        let point = try Self.row("shared", image: "https://image.anitabi.cn/points/22759/scene.jpg")
        let reference = try #require(AtlasPublicScreenshot(workID: 22759, point: point))
        let id = reference.id
        let url = reference.imageURL
        let image = try #require(Data(base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGOQrHgIAAIgAXPH1/6VAAAAAElFTkSuQmCC"))
        let first = await media.remotePreview(for: id, url: url, publicReference: reference) { image }
        let cached = await media.remotePreview(for: id, url: url) { Issue.record("Unexpected reload"); return Data() }
        #expect(first != nil && first === cached)
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        let jpeg = try #require(files.first { $0.pathExtension == "jpg" })
        #expect(try Data(contentsOf: jpeg).starts(with: [0xff, 0xd8]))

        let offline = AtlasLocalMedia(directory: nil, previewDirectory: directory)
        let restored = try #require(await offline.cachedPublicPreview(for: id))
        #expect(restored.0.width == 1 && restored.1 == "Example spot")
        let other = try #require(AnitabiSourceKey(bangumiID: 49892, pointID: id.pointID))
        #expect(await offline.cachedPublicPreview(for: other) == nil)
        let miss = await offline.remotePreview(for: other, url: url) { throw URLError(.notConnectedToInternet) }
        #expect(miss == nil)
        let changed = await offline.remotePreview(for: id, url: url.appending(path: "changed")) { Data() }
        #expect(changed == nil)
        let retry = await offline.remotePreview(for: id, url: url.appending(path: "changed")) {
            Issue.record("Immediate retry"); return image
        }
        #expect(retry == nil)

        let limited = AtlasLocalMedia(directory: nil, previewDirectory: directory, diskBudget: 0)
        let visible = await limited.remotePreview(for: other, url: url) { image }
        #expect(visible != nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
    }

    @Test @MainActor func lookupMatchesTheSelectedPointWithinItsWorkAndReusesThatWorksMetadata() async throws {
        var requests: [Int] = []
        let service = AtlasPublicScreenshots { workID in
            requests.append(workID)
            return [
                try Self.row("nearby", image: "https://image.anitabi.cn/points/\(workID)/nearby.jpg?plan=h160"),
                try Self.row("shared", image: "https://image.anitabi.cn/user/0/bangumi/\(workID)/points/shared-123.jpg?plan=h160",
                             credit: "Work \(workID)")
            ]
        }
        let first = try #require(AnitabiSourceKey(bangumiID: 22759, pointID: "shared"))
        let second = try #require(AnitabiSourceKey(bangumiID: 49892, pointID: "shared"))
        let absent = try #require(AnitabiSourceKey(bangumiID: 22759, pointID: "unmatched"))

        async let simultaneous = service.reference(for: absent)
        let preview = try #require(await service.reference(for: first))
        let missing = try await simultaneous
        #expect(missing == nil)
        #expect(preview.id == first && preview.credit == "Work 22759")
        #expect(preview.imageURL.query == "plan=h360")
        #expect(preview.highResolutionImageURL?.query == nil)
        #expect(preview.highResolutionImageURL?.path == preview.imageURL.path)
        #expect(preview.sourceURL.host == "example.com")
        #expect(try await service.reference(for: absent) == nil)
        #expect(try await service.reference(for: second)?.credit == "Work 49892")
        #expect(requests == [22759, 49892])
    }

    @Test func acceptsTheImageLinkedByTheExactAPIRowEvenWithALegacyFilename() throws {
        let paths = [
            "points/115908/spot_1716607069889.jpg",
            "points/115908/9838c543b1e9e29833de087c61a4a39a.jpeg",
            "points/115908/old-point_1716608362043.jpg",
        ]
        for path in paths {
            let row = try Self.row("spot", image: "https://image.anitabi.cn/\(path)")
            let preview = try #require(AtlasPublicScreenshot(workID: 115908, point: row))
            #expect(preview.id.pointID == "spot")
            #expect(preview.imageURL.path == "/\(path)")
            #expect(preview.highResolutionImageURL?.path == "/\(path)")
        }
    }

    @Test func onlyFirstPartyImagesWithMatchingWorkAndAttributionAreEligible() throws {
        let valid = "https://image.anitabi.cn/points/22759/spot.jpg"
        #expect(try AtlasPublicScreenshot(workID: 22759, point: Self.row("spot", image: valid)) != nil)
        #expect(try AtlasPublicScreenshot(workID: 49892, point: Self.row("spot", image: valid)) == nil)
        #expect(try AtlasPublicScreenshot(workID: 22759, point: Self.row("spot", image: valid, credit: " ")) == nil)
        #expect(try AtlasPublicScreenshot(workID: 22759, point: Self.row("spot", image: valid, origin: "http://example.com")) == nil)
        let external = "https://other.example/points/22759/spot.jpg"
        #expect(try AtlasPublicScreenshot(workID: 22759, point: Self.row("spot", image: external)) == nil)
    }

    @Test func mapFallbackLinksToThatExactWorkAndPoint() throws {
        let point = try #require(AnitabiSourceKey(bangumiID: 115908, pointID: "spot+a&b"))
        let url = try #require(AtlasPublicScreenshots.pointMapURL(for: point))
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(components.host == "anitabi.cn" && components.path == "/map")
        #expect(components.queryItems == [
            URLQueryItem(name: "bangumiId", value: "115908"),
            URLQueryItem(name: "pid", value: point.pointID)
        ])
    }

    private static func row(_ id: String, image: String, credit: String = "Example creator",
                            origin: String = "https://example.com/source") throws -> AnitabiDetailPoint {
        let data = try JSONSerialization.data(withJSONObject: [
            "id": id, "name": "Example spot", "image": image, "origin": credit, "originURL": origin
        ])
        return try JSONDecoder().decode(AnitabiDetailPoint.self, from: data)
    }
}
