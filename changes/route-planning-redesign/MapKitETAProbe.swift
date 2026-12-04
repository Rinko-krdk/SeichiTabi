// Standalone diagnostic. This file is outside all SeichiTabi targets.
import Foundation
import MapKit

struct ProbeRoute: Identifiable {
    let id: String
    let name: String
    let source: CLLocationCoordinate2D
    let destination: CLLocationCoordinate2D

    init(_ id: String, _ name: String, _ source: (Double, Double), _ destination: (Double, Double)) {
        self.id = id
        self.name = name
        self.source = .init(latitude: source.0, longitude: source.1)
        self.destination = .init(latitude: destination.0, longitude: destination.1)
    }

    // Public map pins near the entrances. Use these exact pins in the map control.
    static let routes: [Self] = [
        .init("tokyo", "秋葉原 → 新宿", (35.69838, 139.77306), (35.69092, 139.70026)),
        .init("kanazawa", "金沢駅 → 兼六園", (36.57810, 136.64803), (36.56210, 136.66248)),
        .init("numazu", "沼津駅 → 伊豆三津シーパラダイス", (35.10320, 138.85970), (35.02090, 138.89730)),
        .init("himi", "高岡駅 → 雨晴駅", (36.74083, 137.01670), (36.81656, 137.03740)),
        .init("oito", "糸魚川駅 → 南小谷駅", (37.04372, 137.86129), (36.77473, 137.90829)),
        .init("hokuriku", "富山駅 → 金沢駅", (36.70163, 137.21346), (36.57810, 136.64803)),
        .init("kamakura", "長谷駅 → 鎌倉高校前駅", (35.31139, 139.53639), (35.30667, 139.50056)),
    ]

    func controlURL(walking: Bool) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "maps.apple.com"
        components.path = "/directions"
        components.queryItems = [
            .init(name: "source", value: "\(source.latitude),\(source.longitude)"),
            .init(name: "destination", value: "\(destination.latitude),\(destination.longitude)"),
            .init(name: "mode", value: walking ? "walking" : "transit"),
        ]
        return components.url
    }
}

enum ProbeMode: String, CaseIterable {
    case depart, arrive, now, walk, walkDepart, walkArrive

    var transportType: MKDirectionsTransportType { [.walk,.walkDepart,.walkArrive].contains(self) ? .walking : .transit }

    func apply(_ date: Date?, to request: MKDirections.Request) {
        request.transportType = transportType
        switch self {
        case .depart, .walkDepart: request.departureDate = date
        case .arrive, .walkArrive: request.arrivalDate = date
        case .now, .walk: break
        }
    }

    var needsTime: Bool { [.depart,.arrive,.walkDepart,.walkArrive].contains(self) }
}

struct ProbeResult: Encodable {
    let route: String
    let mode: String
    let os: String
    let requestedTime: Date?
    var requestID = UUID()
    var recordedAt = Date()
    var apiInvocations = 0
    var origin: [Double] = []
    var destination: [Double] = []
    var timeout = false
    var cancelled = false
    var elapsedSeconds = 0.0
    var returnedTransportType: UInt?
    var expectedDeparture: Date?
    var expectedArrival: Date?
    var travelSeconds: Double?
    var distanceMeters: Double?
    var errorDomain: String?
    var errorCode: Int?
    var errorDescription: String?

    var json: String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }
}

@MainActor
func runProbe(route: ProbeRoute, mode: ProbeMode, time: Date?) async -> ProbeResult {
    let request = MKDirections.Request()
    func mapItem(_ coordinate: CLLocationCoordinate2D) -> MKMapItem {
        MKMapItem(location: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude), address: nil)
    }
    request.source = mapItem(route.source)
    request.destination = mapItem(route.destination)
    mode.apply(time, to: request)
    let started = ProcessInfo.processInfo.systemUptime
    let directions = MKDirections(request: request)
    var result = ProbeResult(route: route.id, mode: mode.rawValue,
        os: ProcessInfo.processInfo.operatingSystemVersionString, requestedTime: time)
    result.origin = [route.source.latitude,route.source.longitude]
    result.destination = [route.destination.latitude,route.destination.longitude]
    var requestIssued = false
    var timedOut = false
    let deadline = Task { @MainActor in
        do { try await Task.sleep(for:.seconds(20)); timedOut = true; directions.cancel() } catch {}
    }
    defer { deadline.cancel() }
    do {
        let response = try await withTaskCancellationHandler {
            try Task.checkCancellation()
            requestIssued = true
            return try await directions.calculateETA()
        } onCancel: { Task { @MainActor in directions.cancel() } }
        result.returnedTransportType = response.transportType.rawValue
        result.expectedDeparture = response.expectedDepartureDate
        result.expectedArrival = response.expectedArrivalDate
        result.travelSeconds = response.expectedTravelTime
        result.distanceMeters = response.distance
    } catch {
        let failure = error as NSError
        result.errorDomain = failure.domain
        result.errorCode = failure.code
        result.errorDescription = failure.localizedDescription
    }
    result.apiInvocations = requestIssued ? 1 : 0
    result.timeout = timedOut
    result.cancelled = Task.isCancelled
    result.elapsedSeconds = ProcessInfo.processInfo.systemUptime - started
    return result
}

#if os(macOS)
@main
struct ProbeCLI {
    @MainActor
    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        if args == ["--check-links"] {
            for route in ProbeRoute.routes {
                for walking in [false, true] {
                    guard let url = route.controlURL(walking: walking) else { exit(1) }
                    print(url.absoluteString)
                }
            }
            return
        }
        if args == ["--list"] {
            for route in ProbeRoute.routes {
                print("\(route.id)  \(route.name)  \(route.source.latitude),\(route.source.longitude) → \(route.destination.latitude),\(route.destination.longitude)")
            }
            return
        }
        let usage = "Usage: probe --list | --check-links | [--dry-run] <route> <depart|arrive|now|walk|walkDepart|walkArrive> [ISO-8601 date with offset]"
        let dryRun = args.first == "--dry-run"
        let inputs = dryRun ? Array(args.dropFirst()) : args
        guard (2...3).contains(inputs.count),
              let route = ProbeRoute.routes.first(where: { $0.id == inputs[0] }),
              let mode = ProbeMode(rawValue: inputs[1]) else {
            fputs(usage + "\n", stderr)
            exit(2)
        }
        let time = inputs.count == 3 ? ISO8601DateFormatter().date(from: inputs[2]) : nil
        guard (mode.needsTime && time != nil) || (!mode.needsTime && inputs.count == 2) else {
            fputs(usage + "\n", stderr)
            exit(2)
        }
        if dryRun {
            print(route.id, mode.rawValue, time.map { ISO8601DateFormatter().string(from: $0) } ?? "—")
            return
        }
        let result = await runProbe(route: route, mode: mode, time: time)
        print(result.json)
        exit(result.errorCode == nil && !result.timeout && !result.cancelled ? 0 : 1)
    }
}
#elseif os(iOS)
import SwiftUI

@main
struct ProbeApp: App {
    var body: some Scene { WindowGroup { ProbeScreen() } }
}

private struct ProbeScreen: View {
    @State private var routeID = "tokyo"
    @State private var mode = ProbeMode.depart
    @State private var time = Date.now
    @State private var output = ""
    @State private var running = false
    @State private var operation: Task<Void,Never>?
    @State private var history = ""

    var body: some View {
        Form {
            Picker("Route", selection: $routeID) {
                ForEach(ProbeRoute.routes) { Text($0.name).tag($0.id) }
            }
            Picker("Request", selection: $mode) {
                ForEach(ProbeMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            if mode.needsTime {
                DatePicker("Time in Japan", selection: $time)
                    .environment(\.timeZone, TimeZone(identifier: "Asia/Tokyo") ?? .current)
            }
            if let route = ProbeRoute.routes.first(where: { $0.id == routeID }),
               let url = route.controlURL(walking: mode.transportType == .walking) {
                Link("Open Same Endpoints in Apple Maps", destination: url)
            }
            Button("Query ETA") {
                guard let route = ProbeRoute.routes.first(where: { $0.id == routeID }) else { return }
                let requestMode = mode
                let requestTime = mode.needsTime ? time : nil
                running = true
                operation = Task {
                    output = await runProbe(route: route, mode: requestMode, time: requestTime).json
                    history += output + "\n"
                    running = false
                    operation = nil
                }
            }
            .disabled(running)
            if running {
                ProgressView()
                Button("Cancel Query") { operation?.cancel() }
            }
            if !history.isEmpty { ShareLink("Export JSON Lines",item:history) }
            if !output.isEmpty { Text(output).font(.footnote.monospaced()).textSelection(.enabled) }
        }
        .onDisappear { operation?.cancel() }
    }
}
#endif
