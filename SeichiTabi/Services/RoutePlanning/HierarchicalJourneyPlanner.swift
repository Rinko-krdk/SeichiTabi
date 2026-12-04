import Foundation

/// Explicit first-generation/reoptimisation entry; never called by the current UI.
nonisolated enum HierarchicalJourneyPlanner {
    struct Output: Sendable {
        let walking: WalkingClusterPipeline.Output
        let schedule: TransitSchedulePipeline.Output
        let reoptimisationAccepted: Bool
    }
    @concurrent
    static func generate(_ request: WalkingClusterPipeline.Request, referenceDate: Date, timeZoneIdentifier: String,
                         walkingProvider: any WalkingRoutingProvider, broker: TransitCostBroker,
                         bufferMinutes: Int = 5, settings: TransitSchedulePipeline.Settings = .init(),
                         reoptimising previous: TransitSchedulePipeline.Output? = nil) async throws -> Output {
        // This explicit function is initial generation or a requested global preview.
        // Ordinary edits call TransitSchedulePipeline with the existing arrangement.
        let walking = try await WalkingClusterPipeline.plan(request,provider:walkingProvider)
        let reservedIDs = Set(previous?.input.clusters.map(\.id) ?? [])
        var groups: [GlobalScheduleEvaluator.Cluster] = walking.run?.result.groups.enumerated().map { index,group in
            let members = group.map { request.spots[$0].stop.id }
            if let previous, previous.input.clusters.indices.contains(index),
               previous.input.clusters[index].spotIDs == members { return previous.input.clusters[index] }
            var id = "cluster-\(index)"
            while reservedIDs.contains(id) { id = "candidate-" + id }
            return GlobalScheduleEvaluator.Cluster(id:id,spotIDs:members)
        } ?? []
        var accepted = true
        if let previous {
            for (index,cluster) in previous.input.clusters.enumerated() where cluster.locked {
                if !groups.indices.contains(index) || groups[index].spotIDs != cluster.spotIDs {
                    groups = previous.input.clusters; accepted = false; break
                }
                groups[index] = cluster
            }
        }
        let input = GlobalScheduleEvaluator.Input(sessionID:previous?.input.sessionID ?? UUID(),referenceDate:referenceDate,
            timeZoneIdentifier:timeZoneIdentifier,spots:request.spots,clusters:groups,start:request.start,end:request.end,
            departure:request.departure,deadline:request.deadline,walking:walking.states,startConnection:previous?.input.startConnection ?? .walking,
            endConnection:previous?.input.endConnection ?? .walking,bufferMinutes:bufferMinutes,
            maximumWalkingLeg:request.settings.maximumLeg,maximumClusterWalking:request.settings.maximumClusterWalk,
            manualCosts:previous?.input.manualCosts ?? [:],changedGeometry:Set(walking.discrepancies))
        let schedule = try await TransitSchedulePipeline.evaluate(input,broker:broker,settings:settings,reusing:previous)
        return .init(walking:walking,schedule:schedule,reoptimisationAccepted:accepted)
    }
}
