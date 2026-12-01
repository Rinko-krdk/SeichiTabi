nonisolated struct RoutePlanningProblem: Sendable {
    enum Priority: Int, Sendable {
        case low = 1, normal = 2, high = 3
    }

    struct TimeWindow: Sendable {
        let opensAt: Int
        let closesAt: Int

        var isWithinDay: Bool {
            opensAt >= 0 && opensAt < closesAt && closesAt <= 24 * 60
        }
    }

    struct Stop: Sendable {
        let id: String
        let window: TimeWindow?
        let duration: Int
        let isRequired: Bool
        let priority: Priority

        init(id: String, window: TimeWindow? = nil, duration: Int = 15,
             isRequired: Bool = false, priority: Priority = .normal) {
            self.id = id
            self.window = window
            self.duration = duration
            self.isRequired = isRequired
            self.priority = priority
        }
    }

    enum TravelTime: Equatable, Sendable {
        case minutes(Int)
        case unreachable
    }

    struct Leg: Hashable, Sendable {
        let from: String
        let to: String
    }

    enum InputError: Error, Equatable {
        case invalidTripWindow
        case duplicateStopID(String)
        case invalidStopWindow(String)
        case invalidStopDuration(String)
        case missingTravelTime(from: String, to: String)
        case invalidTravelTime(from: String, to: String)
    }

    let startID: String
    let endID: String
    let window: TimeWindow
    let stops: [Stop]
    let stopsByID: [String: Stop]
    private let travelTimes: [String: [String: TravelTime]]

    /// Each leg the solver can try needs an explicit time or an unreachable entry.
    /// Reusing an ID for different roles (such as a round trip) implies zero travel time.
    init(startID: String, endID: String, window: TimeWindow, stops: [Stop],
         travelTimes: [String: [String: TravelTime]]) throws {
        guard window.isWithinDay else { throw InputError.invalidTripWindow }
        var stopsByID: [String: Stop] = [:]
        for stop in stops {
            guard stopsByID[stop.id] == nil else { throw InputError.duplicateStopID(stop.id) }
            guard stop.window?.isWithinDay != false else { throw InputError.invalidStopWindow(stop.id) }
            guard stop.duration > 0 else { throw InputError.invalidStopDuration(stop.id) }
            stopsByID[stop.id] = stop
        }

        let stopIDs = Set(stopsByID.keys)
        for id in stopIDs.union([startID, endID]).sorted() {
            if let time = travelTimes[id]?[id], time != .minutes(0) {
                throw InputError.invalidTravelTime(from: id, to: id)
            }
        }
        for leg in Self.requiredLegs(startID: startID, endID: endID, stopIDs: stopIDs) {
            guard let time = travelTimes[leg.from]?[leg.to] else {
                throw InputError.missingTravelTime(from: leg.from, to: leg.to)
            }
            if case .minutes(let minutes) = time, minutes < 0 {
                throw InputError.invalidTravelTime(from: leg.from, to: leg.to)
            }
        }

        self.startID = startID
        self.endID = endID
        self.window = window
        self.stops = stops
        self.stopsByID = stopsByID
        self.travelTimes = travelTimes
    }

    static func requiredLegs(startID: String, endID: String, stopIDs: Set<String>) -> [Leg] {
        let origins = stopIDs.union([startID]).sorted()
        let destinations = stopIDs.union([endID]).sorted()
        return origins.flatMap { from in
            destinations.compactMap { to in from == to ? nil : Leg(from: from, to: to) }
        }
    }

    func travelMinutes(from: String, to: String) -> Int? {
        if from == to { return 0 }
        guard case .minutes(let minutes) = travelTimes[from]?[to] else { return nil }
        return minutes
    }
}
