// Standalone optimized executable; ordinary tests never contact a live service.
import Foundation

actor M2MockHTTP {
    let barrier: Bool
    let isolated: Bool
    init(barrier: Bool, isolated: Bool) { self.barrier = barrier; self.isolated = isolated }
    func respond(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try await Task.sleep(for: .milliseconds(2)) // Explicit simulated network latency.
        let url = request.url!
        let json = URLComponents(url:url,resolvingAgainstBaseURL:false)!.queryItems!.first { $0.name == "json" }!.value!
        let payload = try JSONSerialization.jsonObject(with:Data(json.utf8)) as! [String:Any]
        func point(_ p: [String:Double]) -> SpotCoordinate { .init(latitude:p["lat"]!,longitude:p["lon"]!) }
        func cost(_ a: [String:Double], _ b: [String:Double]) -> (Double,Double) {
            let distance = WalkingRouting.distance(point(a),point(b))
            let detour = barrier && (a["lon"]! < 139.775) != (b["lon"]! < 139.775) ? 3.0 : 1.15
            return (ceil(distance * detour / 1.3 + (a["lat"]! > b["lat"]! ? 20 : 0)),distance * detour)
        }
        let object: [String:Any]
        if let sources = payload["sources"] as? [[String:Double]], let targets = payload["targets"] as? [[String:Double]] {
            object = ["units":"kilometers","sources_to_targets": sources.enumerated().map { i,a in
                targets.enumerated().map { j,b -> [String:Any] in
                    let c = cost(a,b)
                    let blocked = isolated && a != b && (a["lat"]! > 36.8 || b["lat"]! > 36.8)
                    return ["from_index":i,"to_index":j,"time":blocked ? NSNull() : NSNumber(value:c.0),
                            "distance":blocked ? NSNull() : NSNumber(value:c.1 / 1000)]
                }
            }]
        } else {
            let locations = payload["locations"] as! [[String:Double]]
            let c = cost(locations[0],locations[1])
            object = ["trip":["status":0,"units":"kilometers","legs":[[
                "summary":["time":c.0,"length":c.1/1000],"shape":Self.encode(locations)
            ]]]]
        }
        return (try JSONSerialization.data(withJSONObject:object),HTTPURLResponse(url:url,statusCode:200,httpVersion:nil,headerFields:nil)!)
    }
    static func encode(_ points: [[String:Double]]) -> String {
        var result = "", previous = [0,0]
        for point in points { for (i,key) in ["lat","lon"].enumerated() {
            let next = Int((point[key]! * 1_000_000).rounded()), delta = next-previous[i]
            previous[i] = next
            var value = delta < 0 ? ~(delta << 1) : delta << 1
            while value >= 32 { result.unicodeScalars.append(UnicodeScalar((32 | (value & 31))+63)!); value >>= 5 }
            result.unicodeScalars.append(UnicodeScalar(value+63)!)
        } }
        return result
    }
}

@main
struct M2Benchmark {
    static let scenarios: [(String, [(Double,Double)])] = [
        ("akihabara",[(35.6984,139.7731),(35.6992,139.7716),(35.7004,139.7712),(35.7020,139.7732),(35.7030,139.7750)]),
        ("kanazawa",[(36.5781,136.6476),(36.5725,136.6650),(36.5671,136.6625),(36.5613,136.6562),(36.5700,136.6500)]),
        ("numazu",[(35.1030,138.8590),(35.0963,138.8598),(35.0830,138.8591),(35.0752,138.8660),(35.0270,138.8890)]),
        ("toyama",[(36.7012,137.2134),(36.6990,137.2210),(36.6770,137.2120),(36.7450,137.0950),(36.7800,137.0500)]),
        ("barrier",[(35.6984,139.7731),(35.6990,139.7736),(35.7000,139.7760),(35.7010,139.7770),(35.7020,139.7780)]),
        ("isolated",[(36.7012,137.2134),(36.6990,137.2210),(36.6770,137.2120),(36.7450,137.0950),(36.8500,137.0500)])
    ]
    static func main() async throws {
        if CommandLine.arguments.contains("--live") { try await live(); return }
        var rows: [[String:Any]] = []
        for (name, coordinates) in scenarios {
            for (strategy, mode) in [("dense",WalkingClusterPipeline.Strategy.dense),
                                     ("sparse",.sparse(neighbours:1,refinementRounds:0,legsPerRound:12)),
                                     ("refined",.sparse(neighbours:1,refinementRounds:2,legsPerRound:12))] {
                let mock = M2MockHTTP(barrier:name == "barrier",isolated:name == "isolated")
                let provider = ValhallaWalkingProvider(matrixURL:"https://mock.test/sources_to_targets",routeURL:"https://mock.test/route",
                    client:WalkingHTTPClient(minimumInterval:0,retries:0,transport:{ try await mock.respond($0) }))
                let points = coordinates.enumerated().map { i,p in
                    WalkingRouting.Spot(stop:.init(id:String(i),duration:10,isRequired:true),coordinate:.init(latitude:p.0,longitude:p.1))
                }
                var request = WalkingClusterPipeline.Request(spots:points,
                    start:.init(id:"start",coordinate:points[0].coordinate),end:.init(id:"end",coordinate:points.last!.coordinate),
                    departure:480,deadline:1200,transfer:{ _,_,time in ((15-time%15)%15+10,2) })
                request.strategy = mode
                request.settings.maximumLeg = 120
                request.settings.maximumClusterWalk = 240
                let output = try await WalkingClusterPipeline.plan(request,provider:provider)
                rows.append(["case":name,"strategy":strategy,"measurement":"mocked_http_2ms",
                    "matrix_elements":output.metrics.matrixElements,"mock_http_requests":output.metrics.httpRequests,
                    "matrix_http_requests":output.matrixMetrics.httpRequests,
                    "geometry_http_requests":output.metrics.httpRequests-output.matrixMetrics.httpRequests,
                    "solver_evaluations":output.solverEvaluations,
                    "actual_live_http_requests":0,"network_ms":output.metrics.networkSeconds*1000,
                    "solver_ms":output.optimisationSeconds*1000,"end_to_end_ms":output.totalSeconds*1000,
                    "validation":output.validation.rawValue,"unknown_connections":output.unknownConnections,
                    "walking":output.run?.result.walking ?? 0,"clusters":output.run?.result.groups.count ?? 0,
                    "objective":output.run?.result.objective ?? 0,"geometry_failures":output.geometryFailures.count,
                    "refinement_rounds":output.refinementRounds])
            }
        }
        print(String(decoding:try JSONSerialization.data(withJSONObject:rows,options:[.prettyPrinted,.sortedKeys]),as:UTF8.self))
    }
    static func live() async throws {
        // Exactly one 1x2 matrix and one selected route per location, sequentially.
        // No bulk public-server benchmark or automatic retry.
        let provider = ValhallaWalkingProvider(matrixURL:"https://valhalla1.openstreetmap.de/sources_to_targets",
            routeURL:"https://valhalla1.openstreetmap.de/route",client:WalkingHTTPClient(retries:0))
        var rows: [[String:Any]] = []
        for (name, coordinates) in scenarios.prefix(4) {
            let a = SpotCoordinate(latitude:coordinates[0].0,longitude:coordinates[0].1)
            let legs = coordinates[1...2].map { WalkingRouting.Leg(from:a,to:.init(latitude:$0.0,longitude:$0.1)) }
            let matrix = try await provider.matrix(legs)
            let route = try await provider.geometry(legs[0])
            rows.append(["case":name,"matrix_http_requests":matrix.metrics.httpRequests,
                "matrix_elements":matrix.metrics.matrixElements,"matrix_network_ms":matrix.metrics.networkSeconds*1000,
                "states":legs.map { String(describing:matrix.states[$0] ?? .unknown) },
                "geometry_http_requests":route.metrics.httpRequests,"geometry_network_ms":route.metrics.networkSeconds*1000,
                "geometry_failure":route.failure.map { String(describing:$0) } ?? "none",
                "geometry_points":route.geometry?.coordinates.count ?? 0,
                "route_seconds":route.geometry?.cost.seconds ?? -1,
                "route_metres":route.geometry?.cost.metres ?? -1])
            if matrix.states.values.contains(.temporaryFailure(.rateLimited)) || route.failure == .rateLimited { break }
        }
        print(String(decoding:try JSONSerialization.data(withJSONObject:rows,options:[.prettyPrinted,.sortedKeys]),as:UTF8.self))
    }
}
