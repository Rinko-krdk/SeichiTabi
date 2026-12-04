import Foundation

/// Reuses the existing Valhalla matrix adapter. Limits are client safety bounds,
/// not claims about a particular deployment's supported quotas.
nonisolated struct ValhallaWalkingProvider: WalkingRoutingProvider {
    let matrixURL: URL?
    let routeURL: URL?
    let client: WalkingHTTPClient
    let maximumElements: Int

    init(matrixURL: String?, routeURL: String?, maximumElements: Int = 64,
         client: WalkingHTTPClient = WalkingHTTPClient()) {
        self.matrixURL = Self.endpoint(matrixURL)
        self.routeURL = Self.endpoint(routeURL)
        self.maximumElements = min(256, max(1, maximumElements))
        self.client = client
    }

    private static func endpoint(_ value: String?) -> URL? {
        guard let value, let parts = URLComponents(string: value), parts.scheme == "https",
              parts.host?.isEmpty == false, parts.user == nil, parts.password == nil,
              parts.fragment == nil else { return nil }
        return parts.url
    }

    /// Same target sets share a rectangle; unrelated rows do not generate a dense
    /// cross-product. Chunk both dimensions to respect the configured element cap.
    func batches(_ legs: [WalkingRouting.Leg]) -> [[WalkingRouting.Leg]] {
        let unique = Set(legs.filter { $0.from != $0.to })
        let sources = Set(unique.map(\.from)).sorted(by: Self.before)
        let targets = Set(unique.map(\.to)).sorted(by: Self.before)
        if !unique.isEmpty && Double(sources.count * targets.count) <= Double(unique.count) * 1.25 {
            var rectangles: [[WalkingRouting.Leg]] = []
            for offset in stride(from: 0, to: targets.count, by: maximumElements) {
                let chunk = Array(targets[offset..<min(targets.count, offset+maximumElements)])
                let sourceLimit = max(1, maximumElements / chunk.count)
                for start in stride(from: 0, to: sources.count, by: sourceLimit) {
                    rectangles.append(sources[start..<min(sources.count,start+sourceLimit)].flatMap { a in
                        chunk.map { WalkingRouting.Leg(from:a,to:$0) }
                    })
                }
            }
            return rectangles
        }
        var rows: [Set<SpotCoordinate>: [SpotCoordinate]] = [:]
        for source in sources {
            let targets = Set(unique.filter { $0.from == source }.map(\.to))
            rows[targets, default: []].append(source)
        }
        var output: [[WalkingRouting.Leg]] = []
        // Stable construction makes offline HTTP counts reproducible.
        for targets in rows.keys.sorted(by: { a,b in
            a.sorted(by: Self.before).lexicographicallyPrecedes(b.sorted(by: Self.before), by: Self.before)
        }) {
            let ordered = targets.sorted(by: Self.before)
            let origins = rows[targets]!
            for offset in stride(from: 0, to: ordered.count, by: maximumElements) {
                let chunk = Array(ordered[offset..<min(ordered.count, offset+maximumElements)])
                let sourceLimit = max(1, maximumElements / chunk.count)
                for start in stride(from: 0, to: origins.count, by: sourceLimit) {
                    output.append(origins[start..<min(origins.count, start+sourceLimit)].flatMap { a in
                        chunk.map { WalkingRouting.Leg(from: a, to: $0) }
                    })
                }
            }
        }
        return output
    }

    private static func before(_ a: SpotCoordinate, _ b: SpotCoordinate) -> Bool {
        (a.latitude, a.longitude) < (b.latitude, b.longitude)
    }

    func matrix(_ legs: [WalkingRouting.Leg]) async throws -> WalkingRouting.MatrixReply {
        try Task.checkCancellation()
        guard legs.allSatisfy({ $0.from.isValid && $0.to.isValid }) else { throw WalkingRouting.Failure.invalidInput }
        var reply = WalkingRouting.MatrixReply(states: [:])
        for leg in legs where leg.from == leg.to { reply.states[leg] = .known(.init(seconds: 0, metres: 0)) }
        guard let matrixURL else {
            for leg in legs where leg.from != leg.to { reply.states[leg] = .temporaryFailure(.configuration) }
            return reply
        }
        for batch in batches(legs) {
            try Task.checkCancellation()
            let matrix = WalkingTravelTimeService.Matrix(legs: batch)
            var calls = 0, seconds = 0.0
            do {
                let request = try matrix.request(to: matrixURL)
                // GET is the existing deployment-compatible adapter. Fail visibly if
                // a custom cap creates an oversized URI; never silently drop edges.
                guard (request.url?.absoluteString.utf8.count ?? Int.max) <= 8_000 else {
                    throw WalkingRouting.Failure.invalidInput
                }
                let receipt = try await client.data(for: request)
                calls = receipt.requests; seconds = receipt.seconds
                let states = try matrix.costs(from: receipt.data)
                for leg in batch { reply.states[leg] = states[leg] ?? .unknown }
            } catch is CancellationError { throw CancellationError() }
            catch {
                let failure: WalkingRouting.Failure
                if let error = error as? WalkingHTTPClient.RequestFailure {
                    calls = error.requests; seconds = error.seconds; failure = error.reason
                } else { failure = error as? WalkingRouting.Failure ?? .malformedResponse }
                for leg in batch { reply.states[leg] = .temporaryFailure(failure) }
            }
            reply.metrics.httpRequests += calls
            reply.metrics.matrixElements += batch.count * calls
            reply.metrics.networkSeconds += seconds
        }
        return reply
    }

    func geometry(_ leg: WalkingRouting.Leg) async throws -> WalkingRouting.GeometryReply {
        try Task.checkCancellation()
        guard leg.from.isValid && leg.to.isValid else { throw WalkingRouting.Failure.invalidInput }
        if leg.from == leg.to {
            return .init(geometry: .init(leg: leg, cost: .init(seconds: 0, metres: 0), coordinates: [leg.from]), failure: nil)
        }
        guard let routeURL else { return .init(geometry: nil, failure: .configuration) }
        var metrics = WalkingRouting.Metrics()
        do {
            let receipt = try await client.data(for: Self.routeRequest(leg, to: routeURL))
            metrics.httpRequests = receipt.requests
            metrics.networkSeconds = receipt.seconds
            let response = try JSONDecoder().decode(RouteResponse.self, from: receipt.data)
            guard response.trip.status == 0, response.trip.units == "kilometers",
                  response.trip.legs.count == 1 else { throw WalkingRouting.Failure.malformedResponse }
            let route = response.trip.legs[0]
            let cost = WalkingRouting.Cost(seconds: route.summary.time, metres: route.summary.length * 1000)
            let coordinates = try Self.decodePolyline6(route.shape)
            guard cost.isValid, coordinates.count >= 2,
                  WalkingRouting.distance(coordinates[0], leg.from) <= 200,
                  WalkingRouting.distance(coordinates.last!, leg.to) <= 200 else {
                throw WalkingRouting.Failure.malformedResponse
            }
            return .init(geometry: .init(leg: leg, cost: cost, coordinates: coordinates), failure: nil, metrics: metrics)
        } catch is CancellationError { throw CancellationError() }
        catch {
            let failure: WalkingRouting.Failure
            if let error = error as? WalkingHTTPClient.RequestFailure {
                metrics.httpRequests = error.requests; metrics.networkSeconds = error.seconds; failure = error.reason
            } else { failure = error as? WalkingRouting.Failure ?? .malformedResponse }
            return .init(geometry: nil, failure: failure, metrics: metrics)
        }
    }

    static func routeRequest(_ leg: WalkingRouting.Leg, to endpoint: URL) throws -> URLRequest {
        struct Point: Encodable { let lat: Double; let lon: Double }
        struct Payload: Encodable {
            let locations: [Point]
            let costing = "pedestrian"
            let units = "kilometers"
            let directions_type = "none"
        }
        let payload = Payload(locations: [leg.from, leg.to].map { .init(lat: $0.latitude, lon: $0.longitude) })
        guard var parts = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else {
            throw WalkingRouting.Failure.configuration
        }
        var query = parts.queryItems ?? []
        query.removeAll { $0.name == "json" }
        query.append(.init(name: "json", value: String(decoding: try Self.encoder().encode(payload), as: UTF8.self)))
        parts.queryItems = query
        guard let url = parts.url else { throw WalkingRouting.Failure.configuration }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("seichitabi", forHTTPHeaderField: "X-Client-Id")
        return request
    }

    /// Valhalla's native JSON route format uses six-decimal encoded polylines.
    static func decodePolyline6(_ value: String) throws -> [SpotCoordinate] {
        let bytes = Array(value.utf8)
        guard bytes.count <= 2_000_000 else { throw WalkingRouting.Failure.malformedResponse }
        var index = 0
        func delta() throws -> Int64 {
            var result: Int64 = 0
            var shift = 0
            while index < bytes.count && shift <= 30 {
                let byte = Int64(bytes[index]) - 63
                index += 1
                guard (0...63).contains(byte) else { throw WalkingRouting.Failure.malformedResponse }
                result |= (byte & 31) << shift
                if byte < 32 { return result & 1 == 0 ? result >> 1 : ~(result >> 1) }
                shift += 5
            }
            throw WalkingRouting.Failure.malformedResponse
        }
        var latitude: Int64 = 0, longitude: Int64 = 0
        var points: [SpotCoordinate] = []
        while index < bytes.count {
            latitude += try delta(); longitude += try delta()
            let point = SpotCoordinate(latitude: Double(latitude) / 1_000_000, longitude: Double(longitude) / 1_000_000)
            guard point.isValid else { throw WalkingRouting.Failure.malformedResponse }
            points.append(point)
        }
        return points
    }

    private static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys; return encoder
    }

    private struct RouteResponse: Decodable {
        struct Trip: Decodable {
            struct Leg: Decodable {
                struct Summary: Decodable { let time: Double; let length: Double }
                let summary: Summary
                let shape: String
            }
            let status: Int
            let units: String
            let legs: [Leg]
        }
        let trip: Trip
    }
}
