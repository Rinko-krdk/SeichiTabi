import Foundation

nonisolated enum TransitSchedulePipeline {
    struct Settings: Sendable {
        var maximumQueries = 12
        var extraSamplesPerLeg = 2
        var sampleOffsetMinutes = 1
        var sensitiveLegs: Set<TransitRouting.Leg> = []
    }
    struct Sensitivity: Sendable {
        let actualQuery: TransitRouting.Query
        let samples: [TransitRouting.Query: TransitRouting.State]
        let observedArrivalSpreadSeconds: Double?
    }
    struct Output: Sendable {
        let input: GlobalScheduleEvaluator.Input
        let providerID: String
        let brokerSessionID: UUID
        let evaluation: GlobalScheduleEvaluator.Evaluation
        let estimates: [TransitRouting.Query: TransitRouting.State]
        let samples: [Sensitivity]
        let logicalQueries: Int
        let providerAttempts: Int
        let reusedQueries: Int
        let budgetExhausted: Bool
        let notes: [String]
    }

    static func evaluate(_ input: GlobalScheduleEvaluator.Input, broker: TransitCostBroker,
                         settings: Settings = .init(), reusing previous: Output? = nil) async throws -> Output {
        try Task.checkCancellation()
        try GlobalScheduleEvaluator.validate(input)
        guard (1...256).contains(settings.maximumQueries), (0...2).contains(settings.extraSamplesPerLeg),
              (1...30).contains(settings.sampleOffsetMinutes) else { throw GlobalScheduleEvaluator.Failure.invalidInput }
        var table: [TransitRouting.Query:TransitRouting.State] = [:]
        var notes: [String] = []
        let reuseAllowed = previous?.input.sessionID == input.sessionID
            && previous?.input.referenceDate == input.referenceDate && previous?.input.timeZoneIdentifier == input.timeZoneIdentifier
            && previous?.providerID == broker.providerID && previous?.brokerSessionID == broker.sessionID
        if let previous, previous.input.sessionID == input.sessionID {
            for (index,cluster) in previous.input.clusters.enumerated() where cluster.locked {
                if let currentIndex = input.clusters.firstIndex(where:{ $0.id == cluster.id }), !input.clusters[currentIndex].locked { continue }
                if !input.clusters.indices.contains(index) || input.clusters[index] != cluster {
                    notes.append("locked arrangement changed: " + cluster.id)
                }
            }
        }
        var count = 0, attempts = 0, reused = 0
        var exhausted = false
        var evaluation = try GlobalScheduleEvaluator.evaluate(input,estimates:table)
        while let query = evaluation.nextQuery {
            try Task.checkCancellation()
            if reuseAllowed, let state = previous?.estimates[query], let estimate = state.estimate,
               estimate.applies(to:query), estimate.providerID == broker.providerID, estimate.reliability != .unreliable {
                table[query] = state; reused += 1
            } else if count < settings.maximumQueries {
                let reply = try await broker.estimate(query)
                try Task.checkCancellation()
                count += 1; attempts += reply.attempts; table[query] = reply.state
            } else {
                table[query] = .missing(.budgetExhausted); exhausted = true
            }
            evaluation = try GlobalScheduleEvaluator.evaluate(input,estimates:table)
        }
        if evaluation.isComplete {
            let used = Set(evaluation.segments.compactMap { $0.query?.leg })
            if input.manualCosts.keys.contains(where:{ !used.contains($0) }) {
                notes.append("manual costs no longer attached to a scheduled transfer; review changed endpoints or mode")
            }
        }
        // Necessary actual-time queries always take priority over diagnostics.
        var sensitivities: [Sensitivity] = []
        if broker.allowsDepartureSampling && settings.extraSamplesPerLeg > 0 {
            for segment in evaluation.segments {
                guard let actual = segment.query, settings.sensitiveLegs.contains(actual.leg),
                      let base = table[actual]?.estimate, case .depart(let time) = actual.timing else { continue }
                var samples: [TransitRouting.Query:TransitRouting.State] = [:]
                for sign in [-1,1].prefix(settings.extraSamplesPerLeg) {
                    guard count < settings.maximumQueries else { exhausted = true; break }
                    let query = TransitRouting.Query(leg:actual.leg,
                        timing:.depart(time.addingTimeInterval(Double(sign*settings.sampleOffsetMinutes)*60)))
                    let reply = try await broker.estimate(query)
                    try Task.checkCancellation()
                    count += 1; attempts += reply.attempts; samples[query] = reply.state
                }
                let arrivals = [base.arrival] + samples.values.compactMap { $0.estimate?.arrival }
                sensitivities.append(.init(actualQuery:actual,samples:samples,
                    observedArrivalSpreadSeconds:arrivals.count > 1 ? arrivals.max()!.timeIntervalSince(arrivals.min()!) : nil))
            }
        } else if !settings.sensitiveLegs.isEmpty { notes.append("departure sampling not validated or disabled") }
        if !notes.filter({ $0.hasPrefix("locked arrangement changed:") }).isEmpty {
            evaluation = .init(status:.conflicts,isComplete:evaluation.isComplete,clusters:evaluation.clusters,
                segments:evaluation.segments,finish:evaluation.finish,issues:evaluation.issues + notes.filter { $0.hasPrefix("locked arrangement changed:") },
                notes:evaluation.notes,nextQuery:nil,walkingMinutes:evaluation.walkingMinutes,visitingMinutes:evaluation.visitingMinutes,
                waitingMinutes:evaluation.waitingMinutes,transitMinutes:evaluation.transitMinutes,
                bufferMinutes:evaluation.bufferMinutes,omittedOptionalIDs:evaluation.omittedOptionalIDs)
        }
        try Task.checkCancellation()
        return .init(input:input,providerID:broker.providerID,brokerSessionID:broker.sessionID,evaluation:evaluation,estimates:table,samples:sensitivities,
                     logicalQueries:count,providerAttempts:attempts,reusedQueries:reused,budgetExhausted:exhausted,notes:notes)
    }
}

actor TransitScheduleCoordinator {
    private var operation: Task<TransitSchedulePipeline.Output,Error>?
    private var generation = UUID()
    func evaluate(_ input: GlobalScheduleEvaluator.Input, broker: TransitCostBroker,
                  settings: TransitSchedulePipeline.Settings = .init(), reusing previous: TransitSchedulePipeline.Output? = nil) async throws -> TransitSchedulePipeline.Output {
        operation?.cancel()
        let token = UUID(); generation = token
        let task = Task.detached { try await TransitSchedulePipeline.evaluate(input,broker:broker,settings:settings,reusing:previous) }
        operation = task
        return try await withTaskCancellationHandler {
            let output = try await task.value
            try Task.checkCancellation()
            guard generation == token else { throw CancellationError() }
            operation = nil
            return output
        } onCancel: { task.cancel() }
    }
    func cancel() { generation = UUID(); operation?.cancel(); operation = nil }
}
