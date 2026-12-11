import Foundation

/// Encodes and decodes directed Valhalla pedestrian matrices.
nonisolated struct ValhallaMatrix {
    private let legs: Set<WalkingRouting.Leg>
    private let sources: [SpotCoordinate]
    private let targets: [SpotCoordinate]

    init(legs: [WalkingRouting.Leg]) {
        self.legs = Set(legs)
        sources = Self.unique(legs.map(\.from))
        targets = Self.unique(legs.map(\.to))
    }

    func request(to endpoint: URL) throws -> URLRequest {
        let payload = Payload(
            sources: sources.map { .init(lat: $0.latitude, lon: $0.longitude) },
            targets: targets.map { .init(lat: $0.latitude, lon: $0.longitude) }
        )
        let json = String(decoding: try Self.encoder().encode(payload), as: UTF8.self)
        guard var parts = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else {
            throw WalkingRouting.Failure.configuration
        }
        var query = parts.queryItems ?? []
        query.removeAll { $0.name == "json" }
        query.append(URLQueryItem(name: "json", value: json))
        parts.queryItems = query
        guard let url = parts.url else { throw WalkingRouting.Failure.configuration }

        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(AppProject.clientID, forHTTPHeaderField: "X-Client-Id")
        return request
    }

    func costs(from data: Data) throws -> [WalkingRouting.Leg: WalkingRouting.State] {
        let response = try JSONDecoder().decode(Response.self, from: data)
        guard response.units == nil || response.units == "kilometers" else {
            throw WalkingRouting.Failure.malformedResponse
        }
        var states: [WalkingRouting.Leg: WalkingRouting.State] = [:]
        var seen: Set<WalkingRouting.Leg> = []
        for row in response.rows {
            for decoded in row.value ?? [] {
                guard let cell = decoded.value, sources.indices.contains(cell.fromIndex),
                      targets.indices.contains(cell.toIndex) else { continue }
                let leg = WalkingRouting.Leg(from: sources[cell.fromIndex], to: targets[cell.toIndex])
                guard legs.contains(leg) else { continue }
                guard seen.insert(leg).inserted else { states[leg] = .unknown; continue }
                if cell.seconds == nil { states[leg] = .unreachable }
                else if let seconds = cell.seconds, let distance = cell.distance {
                    let cost = WalkingRouting.Cost(seconds: seconds, metres: distance * 1000)
                    states[leg] = cost.isValid ? .known(cost) : .unknown
                } else { states[leg] = .unknown }
            }
        }
        return states
    }

    private static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys; return encoder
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
        let units: String?

        enum CodingKeys: String, CodingKey {
            case rows = "sources_to_targets"
            case units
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
        let seconds: Double?
        let distance: Double?

        enum CodingKeys: String, CodingKey {
            case fromIndex = "from_index"
            case toIndex = "to_index"
            case time, distance
        }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            fromIndex = try values.decode(Int.self, forKey: .fromIndex)
            toIndex = try values.decode(Int.self, forKey: .toIndex)
            distance = try? values.decode(Double.self, forKey: .distance)
            seconds = try values.decode(Double?.self, forKey: .time)
        }
    }
}
