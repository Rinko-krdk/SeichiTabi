import Foundation

nonisolated struct RoutePlanningDraft: Equatable {
    struct Hours: Equatable {
        var opensAt: Int?
        var closesAt: Int?

        var hasInvalidOrder: Bool {
            guard let opensAt, let closesAt else { return false }
            return !(0..<1_440).contains(opensAt) || !(0..<1_440).contains(closesAt) || opensAt >= closesAt
        }
    }

    struct Candidate: Identifiable, Equatable {
        let id: UUID
        let name: String
        let coordinate: SpotCoordinate
        var isIncluded = true
        var isRequired = false
        var priority = RoutePlanningProblem.Priority.normal
        var durationText = "15"
        var hasVisitWindow = false
        var visitHours = Hours()

        init(id: UUID = UUID(), name: String, coordinate: SpotCoordinate) {
            self.id = id
            self.name = name
            self.coordinate = coordinate
        }

        var participates: Bool { isIncluded || isRequired }

        var duration: Int? {
            guard let minutes = Int(durationText.trimmingCharacters(in: .whitespaces)), minutes > 0 else {
                return nil
            }
            return minutes
        }
    }

    enum LocationChoice: Hashable {
        case unselected
        case spot(UUID)
        case custom
        case returnToStart
    }

    struct Endpoint: Equatable {
        var choice = LocationChoice.unselected
        var name = ""
        var latitude = ""
        var longitude = ""

        var trimmedName: String {
            name.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        var customCoordinate: SpotCoordinate? {
            SpotCoordinate.from(latitude: latitude, longitude: longitude)
        }

        var hasCustomLocation: Bool {
            !trimmedName.isEmpty && customCoordinate != nil
        }

        mutating func applyImportedLocation(coordinate: SpotCoordinate, name suggestedName: String?) {
            latitude = SpotCoordinate.text(for: coordinate.latitude)
            longitude = SpotCoordinate.text(for: coordinate.longitude)
            if trimmedName.isEmpty, let suggestedName {
                name = suggestedName
            }
        }
    }

    let tripDate: Date
    let dateDisplayTimeZone: TimeZone
    var timeZone: TimeZone
    var hours = Hours()
    var start = Endpoint()
    var finish = Endpoint()
    var candidates: [Candidate]

    init(tripDate: Date, candidates: [Candidate], deviceTimeZone: TimeZone = .current,
         settings: RoutePlanningSettings? = nil) {
        self.tripDate = tripDate
        dateDisplayTimeZone = deviceTimeZone
        timeZone = deviceTimeZone
        self.candidates = candidates
        if let settings, settings.isValid {
            hours = Hours(opensAt: settings.departure, closesAt: settings.latestArrival)
            start = restoredEndpoint(settings.start)
            finish = restoredEndpoint(settings.finish)
        }
    }

    func updatingSettings(_ saved: RoutePlanningSettings) -> RoutePlanningSettings {
        var updated = saved
        updateLocation(start, saved: &updated.start)
        updateLocation(finish, saved: &updated.finish)
        if !hours.hasInvalidOrder {
            updated.departure = hours.opensAt
            updated.latestArrival = hours.closesAt
        }
        return updated
    }

    private func updateLocation(_ endpoint: Endpoint, saved: inout RoutePlanningSettings.Location?) {
        switch endpoint.choice {
        case .unselected:
            saved = nil
        case .spot(let id):
            if name(for: endpoint) != nil { saved = .spot(id) }
        case .custom:
            if let coordinate = endpoint.customCoordinate, !endpoint.trimmedName.isEmpty {
                saved = .custom(name: endpoint.trimmedName, latitude: coordinate.latitude, longitude: coordinate.longitude)
            }
        case .returnToStart:
            saved = .returnToStart
        }
    }

    private func restoredEndpoint(_ location: RoutePlanningSettings.Location?) -> Endpoint {
        switch location {
        case .spot(let id) where candidates.contains(where: { $0.id == id && $0.coordinate.isValid }):
            return Endpoint(choice: .spot(id))
        case .custom(let name, let latitude, let longitude):
            return Endpoint(choice: .custom, name: name,
                            latitude: SpotCoordinate.text(for: latitude), longitude: SpotCoordinate.text(for: longitude))
        case .returnToStart:
            return Endpoint(choice: .returnToStart)
        case .spot, nil:
            return Endpoint()
        }
    }

    var resolvedFinish: Endpoint {
        finish.choice == .returnToStart ? start : finish
    }

    func name(for endpoint: Endpoint) -> String? {
        switch endpoint.choice {
        case .unselected, .returnToStart:
            nil
        case .spot(let id):
            candidates.first { $0.id == id && $0.coordinate.isValid }?.name
        case .custom:
            endpoint.hasCustomLocation ? endpoint.trimmedName : nil
        }
    }
}
