import Foundation
import Observation

@MainActor
@Observable
final class RoutePlanningViewModel {
    typealias Estimate = @MainActor ([WalkingTravelTime.Leg]) async throws -> [WalkingTravelTime.Leg: RoutePlanningProblem.TravelTime]
    typealias ValidationIssue = RoutePlanningSnapshot.ValidationError.Issue

    struct Result {
        let id: UUID
        let snapshot: RoutePlanningSnapshot
        let itinerary: RouteItinerary
    }

    struct MissingLeg: Identifiable {
        let id: RoutePlanningProblem.Leg
        let fromName: String
        let toName: String
    }

    enum Phase {
        case idle
        case estimating(completed: Int, total: Int)
        case missingEstimates([MissingLeg])
        case configurationUnavailable
        case infeasible(requiredStopsThatCannotFit: [String])
        case failed
    }

    private(set) var phase = Phase.idle
    private(set) var validationIssues: [ValidationIssue] = []
    private(set) var result: Result?
    private(set) var isResultStale = false
    private var hasAttemptedGeneration = false
    @ObservationIgnored private var activeID: UUID?
    @ObservationIgnored private var generationTask: Task<Void, Never>?
    @ObservationIgnored private var estimates: [WalkingTravelTime.Leg: RoutePlanningProblem.TravelTime] = [:]

    var isGenerating: Bool {
        if case .estimating = phase { return true }
        return false
    }

    var hasMissingEstimates: Bool {
        if case .missingEstimates = phase { return true }
        return false
    }

    @discardableResult
    func generate(_ draft: RoutePlanningDraft, estimate: @escaping Estimate) -> Task<Void, Never>? {
        guard !isGenerating else { return nil }
        // Retry just the missing legs. A new generation can recheck provider-reported no-route results.
        if !hasMissingEstimates {
            estimates = estimates.filter { $0.value != .unreachable }
        }
        hasAttemptedGeneration = true
        phase = .idle
        guard let snapshot = validate(draft) else { return nil }
        let id = UUID()
        activeID = id
        phase = .estimating(completed: 0, total: snapshot.legs.count)
        let task = Task { [weak self] in
            guard let self else { return }
            await self.generate(snapshot: snapshot, id: id, estimate: estimate)
        }
        generationTask = task
        return task
    }

    func draftDidChange(_ draft: RoutePlanningDraft) {
        cancelGeneration()
        phase = .idle
        if result != nil { isResultStale = true }
        if hasAttemptedGeneration { _ = validate(draft) }
    }

    func cancelGeneration() {
        guard isGenerating else { return }
        activeID = nil
        generationTask?.cancel()
        generationTask = nil
        phase = .idle
    }

    func snapshotForPreview(_ draft: RoutePlanningDraft) -> RoutePlanningSnapshot? {
        hasAttemptedGeneration = true
        return validate(draft)
    }

    private func validate(_ draft: RoutePlanningDraft) -> RoutePlanningSnapshot? {
        do {
            let snapshot = try RoutePlanningSnapshot(draft: draft)
            validationIssues = []
            return snapshot
        } catch let error as RoutePlanningSnapshot.ValidationError {
            validationIssues = error.issues
        } catch {
            validationIssues = []
            phase = .failed
        }
        return nil
    }

    private func generate(snapshot: RoutePlanningSnapshot, id: UUID, estimate: Estimate) async {
        guard isCurrent(id) else { return }
        defer {
            if activeID == id {
                activeID = nil
                generationTask = nil
            }
        }

        var matrix: [String: [String: RoutePlanningProblem.TravelTime]] = [:]
        var pending: [(leg: RoutePlanningProblem.Leg, coordinates: WalkingTravelTime.Leg)] = []
        var requestLegs: [WalkingTravelTime.Leg] = []
        var seen = Set<WalkingTravelTime.Leg>()
        for leg in snapshot.legs {
            guard let from = snapshot.locationsByID[leg.from], let to = snapshot.locationsByID[leg.to] else {
                phase = .failed
                return
            }
            let coordinates = WalkingTravelTime.Leg(from: from.coordinate, to: to.coordinate)
            if coordinates.from == coordinates.to {
                matrix[leg.from, default: [:]][leg.to] = .minutes(0)
            } else if let existing = estimates[coordinates] {
                matrix[leg.from, default: [:]][leg.to] = existing
            } else {
                pending.append((leg, coordinates))
                if seen.insert(coordinates).inserted { requestLegs.append(coordinates) }
            }
        }

        if !requestLegs.isEmpty {
            let total = snapshot.legs.count
            phase = .estimating(completed: total - pending.count, total: total)
            do {
                let fetched = try await estimate(requestLegs)
                guard isCurrent(id) else { return }
                for entry in pending {
                    guard let travel = fetched[entry.coordinates] else { continue }
                    estimates[entry.coordinates] = travel
                    matrix[entry.leg.from, default: [:]][entry.leg.to] = travel
                }
            } catch WalkingTravelTime.Failure.configurationUnavailable {
                guard isCurrent(id) else { return }
                phase = .configurationUnavailable
                return
            } catch {
                guard isCurrent(id) else { return }
            }
        }

        let missing = snapshot.legs.compactMap { leg -> MissingLeg? in
            guard matrix[leg.from]?[leg.to] == nil,
                  let from = snapshot.locationsByID[leg.from], let to = snapshot.locationsByID[leg.to] else { return nil }
            return MissingLeg(id: leg, fromName: from.name, toName: to.name)
        }
        guard missing.isEmpty else {
            phase = .missingEstimates(missing)
            return
        }

        do {
            switch RoutePlanner.exact(try snapshot.problem(travelTimes: matrix)) {
            case .found(let itinerary):
                result = Result(id: id, snapshot: snapshot, itinerary: itinerary)
                isResultStale = false
                phase = .idle
            case .infeasible:
                phase = .infeasible(requiredStopsThatCannotFit: requiredStopsThatCannotFit(in: snapshot))
            case .heuristicFoundNoItinerary, .exactLimitExceeded:
                phase = .failed
            }
        } catch {
            phase = .failed
        }
    }

    private func isCurrent(_ id: UUID) -> Bool {
        activeID == id && !Task.isCancelled
    }

    private func requiredStopsThatCannotFit(in snapshot: RoutePlanningSnapshot) -> [String] {
        snapshot.stops.compactMap { stop in
            guard stop.isRequired else { return nil }
            let earliest = max(snapshot.window.opensAt, stop.window?.opensAt ?? snapshot.window.opensAt)
            let latest = min(snapshot.window.closesAt, stop.window?.closesAt ?? snapshot.window.closesAt)
            guard stop.duration > latest - earliest else { return nil }
            return snapshot.locationsByID[stop.id]?.name
        }
    }
}
