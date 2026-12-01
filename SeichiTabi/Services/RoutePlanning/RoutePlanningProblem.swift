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

    /// Each pair of distinct IDs needs an explicit time or an unreachable entry.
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

        let locationIDs = Set(stopsByID.keys).union([startID, endID]).sorted()
        for from in locationIDs {
            for to in locationIDs {
                let time = travelTimes[from]?[to]
                if from == to {
                    guard time == nil || time == .minutes(0) else {
                        throw InputError.invalidTravelTime(from: from, to: to)
                    }
                } else {
                    guard let time else { throw InputError.missingTravelTime(from: from, to: to) }
                    if case .minutes(let minutes) = time, minutes < 0 {
                        throw InputError.invalidTravelTime(from: from, to: to)
                    }
                }
            }
        }

        self.startID = startID
        self.endID = endID
        self.window = window
        self.stops = stops
        self.stopsByID = stopsByID
        self.travelTimes = travelTimes
    }

    func travelMinutes(from: String, to: String) -> Int? {
        if from == to { return 0 }
        guard case .minutes(let minutes) = travelTimes[from]?[to] else { return nil }
        return minutes
    }
}
