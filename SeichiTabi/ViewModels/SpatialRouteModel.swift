import Foundation
import Observation

@MainActor @Observable
final class SpatialRouteModel {
    struct Place: Identifiable, Sendable {
        let id: UUID
        let name: String
        let coordinate: SpotCoordinate
    }

    let places: [Place]
    let locations: [UUID: SpotCoordinate]
    private(set) var arrangement: SpatialRouteArrangement
    private(set) var selection: Set<UUID>
    private(set) var proposal: [SpatialRouteArrangement.Group]?
    private(set) var costs: [WalkingRouting.Leg: WalkingRouting.State] = [:]
    private(set) var geometries: [WalkingRouting.Leg: WalkingRouting.Geometry] = [:]
    private(set) var geometryFailures: Set<WalkingRouting.Leg> = []
    private(set) var isWorking = false
    private(set) var failed = false
    private(set) var incompleteMatrix = false
    private(set) var hasUnsavedChanges = false
    var start: RoutePlanningSettings.Location? { didSet { if oldValue != start { edited() } } }
    var finish: RoutePlanningSettings.Location? { didSet { if oldValue != finish { edited() } } }
    let matrixConfigured: Bool
    let geometryConfigured: Bool

    @ObservationIgnored private let provider: any WalkingRoutingProvider
    @ObservationIgnored private var operationID: UUID?
    @ObservationIgnored private var task: Task<Void, Never>?
    /// Device and network acceptance remain pending. This limits the review entry.
    static let previewLimit = 10

    init(places: [Place], settings: RoutePlanningSettings?, provider: any WalkingRoutingProvider,
         matrixConfigured: Bool = true, geometryConfigured: Bool = true) {
        self.places = places
        locations = Dictionary(uniqueKeysWithValues: places.map { ($0.id, $0.coordinate) })
        arrangement = settings?.spatial ?? .init()
        selection = Set(settings?.spatial?.spotIDs ?? places.filter { $0.coordinate.isValid }.map(\.id))
        start = settings?.start
        finish = settings?.finish
        self.provider = provider
        self.matrixConfigured = matrixConfigured
        self.geometryConfigured = geometryConfigured
    }

    var readyToRecommend: Bool {
        !selection.isEmpty && selection.count <= Self.previewLimit
            && selection.allSatisfy { locations[$0]?.isValid == true }
    }

    func coordinate(for location: RoutePlanningSettings.Location?) -> SpotCoordinate? {
        switch location {
        case .spot(let id): locations[id].flatMap { $0.isValid ? $0 : nil }
        case .custom(_, let latitude, let longitude): .init(latitude: latitude, longitude: longitude)
        case .returnToStart: coordinate(for: start == .returnToStart ? nil : start)
        case nil: nil
        }
    }

    func select(_ id: UUID, included: Bool) {
        guard !included || locations[id]?.isValid == true,
              !arrangement.groups.contains(where: { $0.locked && $0.spotIDs.contains(id) }) else { return }
        if included {
            guard selection.insert(id).inserted else { return }
            if !arrangement.groups.isEmpty { arrangement.groups.append(.init(spotIDs: [id])) }
        } else {
            guard selection.remove(id) != nil else { return }
            arrangement.remove(id)
        }
        edited()
    }

    func setPreference(_ preference: SpatialWalkingPreference) {
        guard preference.isValid, preference != arrangement.preference else { return }
        arrangement.preference = preference
        edited()
    }

    func setLock(_ id: UUID) {
        guard let index = groupIndex(id) else { return }
        arrangement.groups[index].locked.toggle()
        edited()
    }

    func moveGroup(_ id: UUID, by offset: Int) {
        guard let index = groupIndex(id), arrangement.groups.indices.contains(index + offset),
              !arrangement.groups[index].locked else { return }
        arrangement.groups.swapAt(index, index + offset)
        edited()
    }

    func moveSpot(_ spot: UUID, in group: UUID, by offset: Int) {
        guard let group = groupIndex(group), !arrangement.groups[group].locked,
              let index = arrangement.groups[group].spotIDs.firstIndex(of: spot),
              arrangement.groups[group].spotIDs.indices.contains(index + offset) else { return }
        arrangement.groups[group].spotIDs.swapAt(index, index + offset)
        edited()
    }

    func moveSpot(_ spot: UUID, to target: UUID?) {
        guard let source = arrangement.groups.first(where: { $0.spotIDs.contains(spot) }),
              !source.locked, source.id != target else { return }
        if let target {
            guard let index = groupIndex(target), !arrangement.groups[index].locked else { return }
            arrangement.groups[index].spotIDs.append(spot)
            if let sourceIndex = groupIndex(source.id) {
                arrangement.groups[sourceIndex].spotIDs.removeAll { $0 == spot }
                if arrangement.groups[sourceIndex].spotIDs.isEmpty { arrangement.groups.remove(at: sourceIndex) }
            }
        } else {
            guard source.spotIDs.count > 1 else { return }
            arrangement.remove(spot)
            arrangement.groups.append(.init(spotIDs: [spot]))
        }
        edited()
    }

    func merge(_ source: UUID, into target: UUID) {
        guard source != target, let a = groupIndex(source), let b = groupIndex(target),
              !arrangement.groups[a].locked, !arrangement.groups[b].locked else { return }
        arrangement.groups[b].spotIDs += arrangement.groups[a].spotIDs
        arrangement.groups.remove(at: a)
        edited()
    }

    @discardableResult
    func recommend() -> Task<Void, Never>? {
        guard readyToRecommend, !isWorking else { return nil }
        let locked = arrangement.groups.filter(\.locked)
        let kept = Set(locked.flatMap(\.spotIDs))
        let stops = places.filter { selection.contains($0.id) && !kept.contains($0.id) }
            .map { SpatialRoutePlanner.Stop(id: $0.id, coordinate: $0.coordinate) }
        let edges = SpatialRoutePlanner.legs(stops.map(\.coordinate)).filter { costs[$0]?.needsData != false }
        let start = coordinate(for: start), finish = coordinate(for: finish)
        let preference = arrangement.preference
        let provider = provider, existingCosts = costs, locations = locations
        let token = begin()
        task = Task { [weak self] in
            do {
                let output = try await Self.buildProposal(stops, locked: locked, locations: locations,
                    edges: edges, costs: existingCosts, provider: provider, preference: preference,
                    start: start, finish: finish)
                guard let self, operationID == token else { return }
                costs = output.costs
                incompleteMatrix = edges.contains { self.costs[$0]?.needsData != false }
                proposal = output.groups
                end()
            } catch { self?.finishFailure(token, error: error) }
        }
        return task
    }

    func applyProposal() {
        guard let proposal, !isWorking else { return }
        arrangement.groups = proposal
        edited()
        refresh()
    }

    func dismissProposal() { proposal = nil }

    @discardableResult
    func refresh(force: Bool = false) -> Task<Void, Never>? {
        guard !isWorking, !arrangement.groups.isEmpty else { return nil }
        let selected = Set(arrangement.groups.flatMap { legs(in: $0) })
        let pending = selected.filter { force || costs[$0]?.needsData != false }
        let geometriesToFetch = selected.filter { force || geometries[$0] == nil || geometryFailures.contains($0) }
        let provider = provider, existingCosts = costs
        let token = begin()
        task = Task { [weak self] in
            do {
                let output = try await Self.refreshLegs(Array(pending), shapes: Array(geometriesToFetch),
                                                         costs: existingCosts, provider: provider)
                guard let self, operationID == token else { return }
                costs = output.costs
                for leg in geometriesToFetch {
                    geometries[leg] = output.geometries[leg]
                }
                geometryFailures.subtract(geometriesToFetch)
                geometryFailures.formUnion(output.failures)
                end()
            } catch { self?.finishFailure(token, error: error) }
        }
        return task
    }

    func legs(in group: SpatialRouteArrangement.Group) -> [WalkingRouting.Leg] {
        zip(group.spotIDs, group.spotIDs.dropFirst()).compactMap { a, b in
            guard let from = locations[a], let to = locations[b], from.isValid, to.isValid else { return nil }
            return .init(from: from, to: to)
        }
    }

    func state(_ leg: WalkingRouting.Leg) -> WalkingRouting.State {
        leg.from == leg.to ? .known(.init(seconds: 0, metres: 0)) : costs[leg] ?? .unknown
    }

    func markSaved() { hasUnsavedChanges = false }

    func cancel() {
        task?.cancel()
        proposal = nil
        end()
    }

    private func edited() {
        cancel()
        hasUnsavedChanges = true
    }

    private func groupIndex(_ id: UUID) -> Int? { arrangement.groups.firstIndex { $0.id == id } }

    private func begin() -> UUID {
        failed = false
        let token = UUID()
        isWorking = true
        operationID = token
        return token
    }

    private func end() {
        operationID = nil
        task = nil
        isWorking = false
    }

    private func finishFailure(_ token: UUID, error: Error) {
        guard operationID == token else { return }
        failed = !(error is CancellationError)
        end()
    }

    @concurrent
    private static func buildProposal(_ stops: [SpatialRoutePlanner.Stop], locked: [SpatialRouteArrangement.Group],
                                      locations: [UUID: SpotCoordinate], edges: [WalkingRouting.Leg],
                                      costs: [WalkingRouting.Leg: WalkingRouting.State],
                                      provider: any WalkingRoutingProvider, preference: SpatialWalkingPreference,
                                      start: SpotCoordinate?, finish: SpotCoordinate?) async throws
        -> (groups: [SpatialRouteArrangement.Group], costs: [WalkingRouting.Leg: WalkingRouting.State]) {
        let updated = try await acquire(edges, costs: costs, provider: provider)
        let result = try SpatialRoutePlanner.recommend(stops, costs: updated, preference: preference, start: start, finish: finish)
        let groups = result.groups.map { SpatialRouteArrangement.Group(spotIDs: $0) }
        return (SpatialRoutePlanner.preservingLocks(locked, in: groups, locations: locations, start: start, finish: finish), updated)
    }

    @concurrent
    private static func refreshLegs(_ pending: [WalkingRouting.Leg], shapes: [WalkingRouting.Leg],
                                    costs: [WalkingRouting.Leg: WalkingRouting.State],
                                    provider: any WalkingRoutingProvider) async throws
        -> (costs: [WalkingRouting.Leg: WalkingRouting.State], geometries: [WalkingRouting.Leg: WalkingRouting.Geometry],
            failures: Set<WalkingRouting.Leg>) {
        let updated = try await acquire(pending, costs: costs, provider: provider)
        var geometry: [WalkingRouting.Leg: WalkingRouting.Geometry] = [:]
        var failures = Set<WalkingRouting.Leg>()
        for leg in shapes where leg.from != leg.to && updated[leg]?.cost != nil {
            try Task.checkCancellation()
            do {
                let reply = try await provider.geometry(leg)
                if let value = reply.geometry, value.leg == leg, value.cost.isValid {
                    geometry[leg] = value
                } else { failures.insert(leg) }
            } catch is CancellationError { throw CancellationError() }
            catch { failures.insert(leg) }
        }
        return (updated, geometry, failures)
    }

    @concurrent
    private static func acquire(_ pending: [WalkingRouting.Leg], costs: [WalkingRouting.Leg: WalkingRouting.State],
                                provider: any WalkingRoutingProvider) async throws -> [WalkingRouting.Leg: WalkingRouting.State] {
        guard !pending.isEmpty else { return costs }
        var updated = costs
        let reply = try await provider.matrix(pending)
        for leg in pending {
            let value = reply.states[leg] ?? .unknown
            updated[leg] = value.cost?.isValid == false ? .unknown : value
        }
        return updated
    }
}
