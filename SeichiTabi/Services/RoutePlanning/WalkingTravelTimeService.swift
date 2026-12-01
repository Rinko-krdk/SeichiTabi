import Foundation

@MainActor
struct WalkingTravelTimeService {
    private static let timeout: TimeInterval = 15
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }()

    private let endpoint: URL?

    init(endpoint: String? = Bundle.main.object(forInfoDictionaryKey: "ValhallaMatrixURL") as? String) {
        self.endpoint = endpoint.flatMap { value in
            let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let parts = URLComponents(string: text), parts.scheme?.lowercased() == "https",
                  let host = parts.host, !host.isEmpty,
                  parts.user == nil, parts.password == nil, parts.fragment == nil else { return nil }
            return parts.url
        }
    }

    func estimates(for legs: [WalkingTravelTime.Leg]) async throws -> [WalkingTravelTime.Leg: RoutePlanningProblem.TravelTime] {
        try Task.checkCancellation()
        guard legs.allSatisfy({ $0.from.isValid && $0.to.isValid }) else {
            throw WalkingTravelTime.Failure.invalidCoordinates
        }

        var estimates: [WalkingTravelTime.Leg: RoutePlanningProblem.TravelTime] = [:]
        let pending = legs.filter { leg in
            if leg.from != leg.to { return true }
            estimates[leg] = .minutes(0)
            return false
        }
        guard !pending.isEmpty else { return estimates }
        guard let endpoint else { throw WalkingTravelTime.Failure.configurationUnavailable }

        let matrix = Matrix(legs: pending)
        let request = try matrix.request(to: endpoint)
        let (data, response) = try await Self.session.data(for: request)
        try Task.checkCancellation()

        guard let httpResponse = response as? HTTPURLResponse, (200..<300).contains(httpResponse.statusCode) else {
            throw WalkingTravelTime.Failure.serviceUnavailable
        }
        estimates.merge(try matrix.estimates(from: data)) { _, networkEstimate in networkEstimate }
        return estimates
    }

    struct Matrix {
        private let legs: Set<WalkingTravelTime.Leg>
        private let sources: [SpotCoordinate]
        private let targets: [SpotCoordinate]

        init(legs: [WalkingTravelTime.Leg]) {
            self.legs = Set(legs)
            sources = Self.unique(legs.map(\.from))
            targets = Self.unique(legs.map(\.to))
        }

        func request(to endpoint: URL) throws -> URLRequest {
            let payload = Payload(
                sources: sources.map { .init(lat: $0.latitude, lon: $0.longitude) },
                targets: targets.map { .init(lat: $0.latitude, lon: $0.longitude) }
            )
            let json = String(decoding: try JSONEncoder().encode(payload), as: UTF8.self)
            guard var parts = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else {
                throw WalkingTravelTime.Failure.configurationUnavailable
            }
            var query = parts.queryItems ?? []
            query.removeAll { $0.name == "json" }
            query.append(URLQueryItem(name: "json", value: json))
            parts.queryItems = query
            guard let url = parts.url else { throw WalkingTravelTime.Failure.configurationUnavailable }

            var request = URLRequest(url: url, timeoutInterval: WalkingTravelTimeService.timeout)
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            request.setValue("seichitabi", forHTTPHeaderField: "X-Client-Id")
            return request
        }

        func estimates(from data: Data) throws -> [WalkingTravelTime.Leg: RoutePlanningProblem.TravelTime] {
            let response = try JSONDecoder().decode(Response.self, from: data)
            var estimates: [WalkingTravelTime.Leg: RoutePlanningProblem.TravelTime] = [:]
            var duplicateLegs: Set<WalkingTravelTime.Leg> = []
            for row in response.rows {
                for decoded in row.value ?? [] {
                    guard let cell = decoded.value, sources.indices.contains(cell.fromIndex),
                          targets.indices.contains(cell.toIndex) else { continue }
                    let leg = WalkingTravelTime.Leg(from: sources[cell.fromIndex], to: targets[cell.toIndex])
                    guard legs.contains(leg), !duplicateLegs.contains(leg) else { continue }
                    if estimates[leg] != nil {
                        estimates[leg] = nil
                        duplicateLegs.insert(leg)
                    } else {
                        estimates[leg] = cell.estimate
                    }
                }
            }
            return estimates
        }

        private static func unique(_ points: [SpotCoordinate]) -> [SpotCoordinate] {
            var seen: Set<SpotCoordinate> = []
            return points.filter { seen.insert($0).inserted }
        }

        private struct Payload: Encodable {
            struct Point: Encodable {
                let lat: Double
                let lon: Double
            }

            let costing = "pedestrian"
            let verbose = true
            let sources: [Point]
            let targets: [Point]
        }

        private struct Response: Decodable {
            let rows: [MatrixValue<[MatrixValue<Cell>]>]

            enum CodingKeys: String, CodingKey {
                case rows = "sources_to_targets"
            }
        }

        private struct MatrixValue<Value: Decodable>: Decodable {
            let value: Value?

            init(from decoder: Decoder) {
                value = try? Value(from: decoder)
            }
        }

        private struct Cell: Decodable {
            let fromIndex: Int
            let toIndex: Int
            let estimate: RoutePlanningProblem.TravelTime

            enum CodingKeys: String, CodingKey {
                case fromIndex = "from_index"
                case toIndex = "to_index"
                case time
            }

            init(from decoder: Decoder) throws {
                let values = try decoder.container(keyedBy: CodingKeys.self)
                fromIndex = try values.decode(Int.self, forKey: .fromIndex)
                toIndex = try values.decode(Int.self, forKey: .toIndex)
                if try values.decodeNil(forKey: .time) {
                    estimate = .unreachable
                } else {
                    estimate = try WalkingTravelTime.rounded(seconds: values.decode(Double.self, forKey: .time))
                }
            }
        }
    }
}
