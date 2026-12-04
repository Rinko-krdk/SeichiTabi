// Entirely offline, synthetic timetables; no MapKit/Valhalla request is sent.
import Foundation

nonisolated struct BenchmarkTransitFailure: TransitCostProvider {
    let providerID = "benchmark-fixture"
    let allowsDepartureSampling = false
    let unvalidated: Bool
    func estimate(_ query: TransitRouting.Query) async throws -> TransitRouting.Reply {
        if !unvalidated { return .init(state:.temporaryFailure(.network)) }
        return .init(state:.known(.init(query:query,departure:query.timing.date,
            arrival:query.timing.date.addingTimeInterval(600),travelSeconds:600,providerID:providerID,
            source:.provider,reliability:.unvalidated,observedAt:query.timing.date)))
    }
}

@main
struct M3Benchmark {
    static let anchor = ISO8601DateFormatter().date(from:"2026-12-05T00:00:00+09:00")!
    static func point(_ i: Int) -> SpotCoordinate { .init(latitude:35+Double(i)*0.001,longitude:139) }
    static func edge(_ a: Int,_ b: Int) -> TransitRouting.Leg { .init(origin:point(a),destination:point(b)) }
    static func main() async throws {
        var rows: [[String:Any]] = []
        for name in ["before","extend_same_service","miss_departure","buffer_misses_service","window_delay",
                     "overall_deadline","last_service","temporary_failure","manual","unvalidated_eta","sensitivity","budget"] {
            var runtimes: [Double] = []
            var row: [String:Any] = [:]
            for _ in 0..<5 {
                let duration = ["miss_departure","window_delay","overall_deadline","last_service"].contains(name) ? 11
                    : ["extend_same_service","sensitivity"].contains(name) ? 10 : 9
                let count = name == "budget" ? 3 : 2
                var input = GlobalScheduleEvaluator.Input(sessionID:UUID(),referenceDate:anchor,timeZoneIdentifier:"Asia/Tokyo",
                    spots:(1...count).map { i in .init(stop:.init(id:String(i),
                        window:name == "window_delay" && i == 2 ? .init(opensAt:0,closesAt:50) : nil,
                        duration:i == 1 ? duration : 5,isRequired:true),coordinate:point(i)) },
                    clusters:(1...count).map { .init(id:"c\($0)",spotIDs:[String($0)]) },
                    start:.init(id:"start",coordinate:point(1)),end:.init(id:"end",coordinate:point(count)),
                    departure:0,deadline:name == "overall_deadline" ? 80 : 300,walking:[:],
                    bufferMinutes:name == "buffer_misses_service" ? 2 : 0)
                if name == "manual" {
                    input.manualCosts[edge(1,2)] = .init(seconds:600,confirmedTiming:.depart(input.date(duration)),confirmedAt:anchor)
                }
                let simulator = SimulatedTransitProvider(services:[
                    edge(1,2):(name == "last_service" ? [10] : [10,70,130]).map { .init(departure:input.date($0),rideSeconds:1200) },
                    edge(2,3):[40,120,200].map { .init(departure:input.date($0),rideSeconds:600) }])
                let provider: any TransitCostProvider = ["temporary_failure","unvalidated_eta"].contains(name)
                    ? BenchmarkTransitFailure(unvalidated:name == "unvalidated_eta") : simulator
                let broker = TransitCostBroker(provider:provider,minimumInterval:0,retries:0)
                var settings = TransitSchedulePipeline.Settings()
                if name == "sensitivity" { settings.sensitiveLegs = [edge(1,2)] }
                if name == "budget" { settings.maximumQueries = 1 }
                let tick = ProcessInfo.processInfo.systemUptime
                let output = try await TransitSchedulePipeline.evaluate(input,broker:broker,settings:settings)
                runtimes.append((ProcessInfo.processInfo.systemUptime-tick)*1000)
                row = ["case":name,"measurement":"offline_simulated_timetable","live_api_requests":0,
                    "status":output.evaluation.status.rawValue,"complete":output.evaluation.isComplete,
                    "finish_minute":output.evaluation.finish.map { $0 as Any } ?? NSNull(),
                    "queries":output.logicalQueries,"provider_invocations":output.providerAttempts,
                    "budget_exhausted":output.budgetExhausted,"issues":output.evaluation.issues,
                    "opening_wait_minutes":output.evaluation.waitingMinutes,"buffer_minutes":output.evaluation.bufferMinutes,
                    "transit_total_minutes":output.evaluation.transitMinutes,
                    "arrival_spread_seconds":output.samples.first?.observedArrivalSpreadSeconds.map { $0 as Any } ?? NSNull()]
            }
            row["median_ms_5_runs"] = runtimes.sorted()[2]
            rows.append(row)
        }
        print(String(decoding:try JSONSerialization.data(withJSONObject:rows,options:[.prettyPrinted,.sortedKeys]),as:UTF8.self))
    }
}
