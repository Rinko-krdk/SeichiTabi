import CoreLocation
import Foundation

nonisolated enum VisitCheckInError: LocalizedError, Equatable {
    case invalidPlace, invalidLocation, staleLocation, inaccurateLocation
    case outsideRange(Double), visitedToday, permissionDenied, permissionRestricted, locationUnavailable

    var errorDescription: String? {
        switch self {
        case .invalidPlace: "This place does not have valid coordinates."
        case .invalidLocation: "Your location could not be verified. Try again."
        case .staleLocation: "Your location is out of date. Try again."
        case .inaccurateLocation: "Location accuracy is too low. Move outdoors and try again."
        case .outsideRange(let distance):
            "You are \(DistanceText.format(distance)) away. Move within \(DistanceText.format(VisitCheckInPolicy.radiusMeters)) to check in."
        case .visitedToday: "You have already checked in here today."
        case .permissionDenied: "Location access is off. Allow While Using the App in Settings."
        case .permissionRestricted: "Location access is restricted on this device."
        case .locationUnavailable: "Your location is unavailable. Try again."
        }
    }
}

nonisolated enum VisitCheckInPolicy {
    static let radiusMeters: CLLocationDistance = 100
    static let maximumHorizontalAccuracyMeters: CLLocationAccuracy = 50
    static let maximumLocationAge: TimeInterval = 30
    static let futureTimestampTolerance: TimeInterval = 5

    static func authorizationError(for status: CLAuthorizationStatus) -> VisitCheckInError? {
        switch status {
        case .denied: .permissionDenied
        case .restricted: .permissionRestricted
        default: nil
        }
    }

    static func distance(to coordinate: SpotCoordinate, from location: CLLocation,
                         at now: Date) throws -> CLLocationDistance {
        guard coordinate.isValid else { throw VisitCheckInError.invalidPlace }
        let actual = location.coordinate
        guard actual.latitude.isFinite, actual.longitude.isFinite,
              CLLocationCoordinate2DIsValid(actual) else { throw VisitCheckInError.invalidLocation }
        let age = now.timeIntervalSince(location.timestamp)
        guard age.isFinite, age >= -futureTimestampTolerance, age <= maximumLocationAge else {
            throw VisitCheckInError.staleLocation
        }
        guard location.horizontalAccuracy.isFinite,
              location.horizontalAccuracy >= 0,
              location.horizontalAccuracy <= maximumHorizontalAccuracyMeters else {
            throw VisitCheckInError.inaccurateLocation
        }
        let result = location.distance(from: CLLocation(latitude: coordinate.latitude,
                                                        longitude: coordinate.longitude))
        guard result.isFinite else { throw VisitCheckInError.invalidLocation }
        return result
    }

    static func validate(to coordinate: SpotCoordinate, from location: CLLocation,
                         at now: Date) throws -> CLLocationDistance {
        let distance = try distance(to: coordinate, from: location, at: now)
        guard isWithinRange(distance) else { throw VisitCheckInError.outsideRange(distance) }
        return distance
    }

    static func isWithinRange(_ distance: CLLocationDistance) -> Bool {
        distance.isFinite && distance >= 0 && distance <= radiusMeters
    }

    static func localDayID(for date: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func isValidDayID(_ value: String) -> Bool {
        let characters = Array(value.utf8)
        guard characters.count == 10, characters[4] == 45, characters[7] == 45 else { return false }
        guard characters.enumerated().allSatisfy({ entry in
            let (index, byte) = entry
            return index == 4 || index == 7 || (48...57).contains(byte)
        }), let year = Int(value.prefix(4)), let month = Int(value.dropFirst(5).prefix(2)),
            let day = Int(value.suffix(2)), (1...9999).contains(year) else { return false }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else {
            return false
        }
        let result = calendar.dateComponents([.year, .month, .day], from: date)
        return result.year == year && result.month == month && result.day == day
    }

    static func visitedToday(_ visits: [VisitLog], at now: Date, timeZone: TimeZone) -> Bool {
        let today = localDayID(for: now, timeZone: timeZone)
        return visits.contains { visit in
            (visit.localDayID ?? localDayID(for: visit.date, timeZone: timeZone)) == today
        }
    }
}
