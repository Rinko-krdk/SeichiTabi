import Foundation

/// MapKit does not expose an HTTP request. This typed queue mirrors the M2
/// subscriber lifecycle without adapting SDK calls into fictitious HTTP URLs.
actor TransitCostBroker {
    nonisolated let sessionID = UUID()
    nonisolated let providerID: String
    nonisolated let allowsDepartureSampling: Bool
    private let provider: any TransitCostProvider
    private let concurrency: Int
    private let interval: Double
    private let timeout: Double
    private let retries: Int
    private var active = 0
    private var nextStart = Date.distantPast
    private var throttled = false
    private struct Flight {
        var waiters: [UUID: CheckedContinuation<TransitRouting.Reply, Error>]
        var task: Task<Void, Never>?
    }
    private var flights: [TransitRouting.Query: Flight] = [:]
    private var queue: [TransitRouting.Query] = []

    init(provider: any TransitCostProvider, concurrency: Int = 1, minimumInterval: Double = 1,
         timeout: Double = 15, retries: Int = 1) {
        self.provider = provider
        providerID = provider.providerID
        allowsDepartureSampling = provider.allowsDepartureSampling
        self.concurrency = min(4,max(1,concurrency))
        interval = minimumInterval.isFinite ? min(60,max(0,minimumInterval)) : 1
        self.timeout = timeout.isFinite ? min(60,max(0.001,timeout)) : 15
        self.retries = min(2,max(0,retries))
    }
    var subscriberCount: Int { flights.values.reduce(0) { $0 + $1.waiters.count } }
    /// A throttled broker is intentionally replaced on an explicit later retry.
    func estimate(_ query: TransitRouting.Query) async throws -> TransitRouting.Reply {
        guard query.isValid else { return .init(state:.temporaryFailure(.malformedResponse),attempts:0) }
        try Task.checkCancellation()
        if throttled { return .init(state:.temporaryFailure(.rateLimited),attempts:0) }
        let token = UUID()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                if Task.isCancelled { continuation.resume(throwing:CancellationError()); return }
                if flights[query] != nil { flights[query]!.waiters[token] = continuation }
                else { flights[query] = .init(waiters:[token:continuation]); queue.append(query); pump() }
            }
        } onCancel: { Task { await self.cancel(query,token:token) } }
    }
    private func cancel(_ query: TransitRouting.Query, token: UUID) {
        guard var flight = flights[query], let waiter = flight.waiters.removeValue(forKey:token) else { return }
        waiter.resume(throwing:CancellationError())
        if flight.waiters.isEmpty && flight.task == nil {
            flights[query] = nil; queue.removeAll { $0 == query }
        } else {
            flights[query] = flight
            if flight.waiters.isEmpty { flight.task?.cancel() }
        }
    }
    private func pump() {
        while active < concurrency && !queue.isEmpty {
            let query = queue.removeFirst()
            guard flights[query] != nil else { continue }
            active += 1
            flights[query]!.task = Task {
                var attempts = 0
                do {
                    var reply = TransitRouting.Reply(state:.missing(.notRequested),attempts:0)
                    for retry in 0...retries {
                        try Task.checkCancellation()
                        if throttled { reply = .init(state:.temporaryFailure(.rateLimited),attempts:0); break }
                        let now = Date(), start = max(Date(),nextStart)
                        nextStart = start.addingTimeInterval(interval)
                        if start > now { try await Task.sleep(for:.seconds(start.timeIntervalSince(now))) }
                        try Task.checkCancellation()
                        if throttled { reply = .init(state:.temporaryFailure(.rateLimited),attempts:0); break }
                        reply = try await Self.request(provider,query:query,timeout:timeout)
                        attempts += reply.attempts
                        if case .known(let estimate) = reply.state,
                           !estimate.applies(to:query) || estimate.providerID != providerID {
                            reply = .init(state:.unavailable(.unreliableResponse),attempts:0)
                        }
                        if reply.state == .temporaryFailure(.rateLimited) { throttled = true; break }
                        if case .temporaryFailure(let error) = reply.state,
                           [.timeout,.network,.service].contains(error), retry < retries { continue }
                        break
                    }
                    try Task.checkCancellation()
                    finish(query,result:.success(.init(state:reply.state,attempts:attempts)))
                } catch { finish(query,result:.failure(error)) }
            }
        }
    }
    private static func request(_ provider: any TransitCostProvider, query: TransitRouting.Query,
                                timeout: Double) async throws -> TransitRouting.Reply {
        try await withThrowingTaskGroup(of:TransitRouting.Reply.self) { group in
            group.addTask {
                do { return try await provider.estimate(query) }
                catch is CancellationError { throw CancellationError() }
                catch let error as TransitRouting.Failure { return .init(state:.temporaryFailure(error)) }
                catch let error as URLError { return .init(state:.temporaryFailure(error.code == .timedOut ? .timeout : .network)) }
                catch { return .init(state:.temporaryFailure(.service)) }
            }
            group.addTask {
                try await Task.sleep(for:.seconds(timeout))
                return .init(state:.temporaryFailure(.timeout))
            }
            defer { group.cancelAll() }
            return try await group.next()!
        }
    }
    private func finish(_ query: TransitRouting.Query, result: Result<TransitRouting.Reply, Error>) {
        guard let flight = flights.removeValue(forKey:query) else { return }
        active -= 1
        if flight.task?.isCancelled == true && !flight.waiters.isEmpty {
            flights[query] = .init(waiters:flight.waiters); queue.append(query); pump(); return
        }
        for (index,waiter) in flight.waiters.values.enumerated() {
            switch result {
            case .success(let reply): waiter.resume(returning:.init(state:reply.state,attempts:index == 0 ? reply.attempts : 0))
            case .failure(let error): waiter.resume(throwing:error)
            }
        }
        pump()
    }
}
