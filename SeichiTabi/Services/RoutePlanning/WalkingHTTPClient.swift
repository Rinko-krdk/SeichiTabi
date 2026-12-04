import Foundation

/// One client per provider session. Queued work and identical in-flight GETs are shared;
/// cancelling a subscriber only cancels the underlying task when nobody needs it.
actor WalkingHTTPClient {
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)
    struct Receipt: Sendable {
        let data: Data
        let requests: Int
        let seconds: Double
    }
    private struct Flight {
        let request: URLRequest
        var waiters: [UUID: CheckedContinuation<Receipt, Error>]
        var task: Task<Void, Never>?
    }
    private var flights: [URL: Flight] = [:]
    private var queue: [URL] = []
    private var active = 0
    private var nextStart = Date.distantPast
    private var cooldownUntil = Date.distantPast
    private let concurrency: Int
    private let interval: Double
    private let retries: Int
    private let transport: Transport

    init(concurrency: Int = 1, minimumInterval: Double = 1.1, retries: Int = 1,
         transport: Transport? = nil) {
        self.concurrency = min(4, max(1, concurrency))
        self.interval = minimumInterval.isFinite ? min(60, max(0, minimumInterval)) : 1.1
        self.retries = min(2, max(0, retries))
        if let transport { self.transport = transport }
        else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 15
            config.timeoutIntervalForResource = 20
            config.urlCache = nil
            let session = URLSession(configuration: config)
            self.transport = { request in
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse else { throw WalkingRouting.Failure.malformedResponse }
                return (data, http)
            }
        }
    }

    func data(for request: URLRequest) async throws -> Receipt {
        guard let url = request.url else { throw WalkingRouting.Failure.configuration }
        if cooldownUntil.timeIntervalSinceNow > 5 {
            throw RequestFailure(reason: .rateLimited, requests: 0, seconds: 0)
        }
        let token = UUID()
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                if Task.isCancelled { continuation.resume(throwing: CancellationError()); return }
                if flights[url] != nil { flights[url]!.waiters[token] = continuation }
                else {
                    flights[url] = Flight(request: request, waiters: [token: continuation])
                    queue.append(url)
                    pump()
                }
            }
        } onCancel: {
            Task { await self.cancel(url, token: token) }
        }
    }

    var subscriberCount: Int { flights.values.reduce(0) { $0 + $1.waiters.count } }

    private func cancel(_ url: URL, token: UUID) {
        guard var flight = flights[url], let waiter = flight.waiters.removeValue(forKey: token) else { return }
        waiter.resume(throwing: CancellationError())
        if flight.waiters.isEmpty {
            if let task = flight.task {
                // Keep the slot until the cancelled worker exits; a replacement cannot
                // accidentally receive the old worker's response.
                flight.task = task
                flights[url] = flight
                task.cancel()
            } else {
                flights[url] = nil
                queue.removeAll { $0 == url }
            }
        } else { flights[url] = flight }
    }

    private func pump() {
        while active < concurrency && !queue.isEmpty {
            let url = queue.removeFirst()
            guard let flight = flights[url] else { continue }
            if cooldownUntil.timeIntervalSinceNow > 5 {
                flights[url] = nil
                for waiter in flight.waiters.values {
                    waiter.resume(throwing: RequestFailure(reason: .rateLimited, requests: 0, seconds: 0))
                }
                continue
            }
            active += 1
            let transport = transport, retries = retries
            flights[url]!.task = Task {
                var networkSeconds = 0.0
                var calls = 0
                do {
                    for attempt in 0...retries {
                        try Task.checkCancellation()
                        let delay = self.reserveStart()
                        if delay > 0 { try await Task.sleep(for: .seconds(delay)) }
                        try Task.checkCancellation()
                        do {
                            calls += 1
                            let tick = Date()
                            let data: Data
                            let response: HTTPURLResponse
                            do {
                                (data, response) = try await transport(flight.request)
                                networkSeconds += Date().timeIntervalSince(tick)
                            } catch {
                                networkSeconds += Date().timeIntervalSince(tick)
                                throw error
                            }
                            try Task.checkCancellation()
                            if (200..<300).contains(response.statusCode) {
                                self.complete(url, result: .success(Receipt(data: data, requests: calls,
                                    seconds: networkSeconds)))
                                return
                            }
                            let code = response.statusCode
                            if code == 429 {
                                let delay = Self.retryDelay(response.value(forHTTPHeaderField: "Retry-After"))
                                self.cooldownUntil = Date().addingTimeInterval(delay)
                                self.nextStart = max(self.nextStart, self.cooldownUntil)
                            }
                            if (code == 429 || (500..<600).contains(code)), attempt < retries {
                                // Honour seconds or HTTP-date Retry-After, without unbounded waits.
                                let pause = Self.retryDelay(response.value(forHTTPHeaderField: "Retry-After"))
                                guard pause <= 5 else { throw code == 429 ? WalkingRouting.Failure.rateLimited : WalkingRouting.Failure.http(code) }
                                try await Task.sleep(for: .seconds(pause))
                                continue
                            }
                            throw code == 429 ? WalkingRouting.Failure.rateLimited : WalkingRouting.Failure.http(code)
                        } catch let error as URLError {
                            if error.code == .cancelled { throw CancellationError() }
                            if attempt < retries && [.timedOut, .networkConnectionLost, .notConnectedToInternet].contains(error.code) {
                                try await Task.sleep(for: .milliseconds(250)); continue
                            }
                            throw error.code == .timedOut ? WalkingRouting.Failure.timeout : WalkingRouting.Failure.network
                        }
                    }
                } catch {
                    self.complete(url, result: .failure(error), calls: calls,
                                  seconds: networkSeconds)
                }
            }
        }
    }

    private func reserveStart() -> Double {
        let now = Date()
        let start = max(now, nextStart)
        nextStart = start.addingTimeInterval(interval)
        return max(0, start.timeIntervalSince(now))
    }

    private static func retryDelay(_ value: String?) -> Double {
        guard let value else { return 0.25 }
        if let seconds = Double(value), seconds.isFinite { return max(0, seconds) }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(secondsFromGMT: 0)
        format.dateFormat = "EEE, dd MMM yyyy HH:mm:ss z"
        return format.date(from: value).map { max(0, $0.timeIntervalSinceNow) } ?? 5.1
    }

    struct RequestFailure: Error {
        let reason: WalkingRouting.Failure
        let requests: Int
        let seconds: Double
    }
    private func complete(_ url: URL, result: Result<Receipt, Error>, calls: Int = 0, seconds: Double = 0) {
        guard let flight = flights.removeValue(forKey: url) else { return }
        active -= 1
        if flight.task?.isCancelled == true && !flight.waiters.isEmpty {
            flights[url] = Flight(request: flight.request, waiters: flight.waiters)
            queue.append(url)
            pump()
            return
        }
        // Credit physical requests once, even when more than one subscriber shares it.
        for (index, waiter) in flight.waiters.values.enumerated() {
            switch result {
            case .success(let receipt):
                waiter.resume(returning: Receipt(data: receipt.data, requests: index == 0 ? receipt.requests : 0,
                                                seconds: receipt.seconds))
            case .failure(let error):
                if error is CancellationError { waiter.resume(throwing: error) }
                else { waiter.resume(throwing: RequestFailure(reason: error as? WalkingRouting.Failure ?? .network,
                    requests: index == 0 ? calls : 0, seconds: seconds)) }
            }
        }
        pump()
    }
}
