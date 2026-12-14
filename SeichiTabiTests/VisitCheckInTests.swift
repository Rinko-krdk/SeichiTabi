import CoreLocation
import Foundation
import SwiftData
import Testing
@testable import SeichiTabi

@MainActor
struct VisitCheckInTests {
    private let schema = Schema([Guide.self, GuidePlace.self, SavedPlace.self, VisitLog.self])
    private let coordinate = SpotCoordinate(latitude: 35, longitude: 139)

    private func store() throws -> (ModelContainer, ModelContext, SavedPlace) {
        let container = try ModelContainer(for: schema,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = ModelContext(container)
        let place = try SavedPlaceService().create(
            PlaceDraft(name: "Place", address: "", coordinate: coordinate,
                       note: "", isFavorite: false, photoData: nil), in: context
        )
        return (container, context, place)
    }

    private func location(at date: Date, latitude: Double = 35, longitude: Double = 139,
                          accuracy: Double = 5) -> CLLocation {
        CLLocation(coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
                   altitude: 0, horizontalAccuracy: accuracy, verticalAccuracy: 5, timestamp: date)
    }

    @Test func radiusIncludesExactly100Metres() throws {
        #expect(VisitCheckInPolicy.isWithinRange(99))
        #expect(VisitCheckInPolicy.isWithinRange(100))
        #expect(!VisitCheckInPolicy.isWithinRange(101))
        #expect(VisitCheckInPolicy.isValidDayID("2026-12-14"))
        #expect(!VisitCheckInPolicy.isValidDayID("2026-02-30"))

        let now = Date()
        let here = location(at: now)
        #expect(try VisitCheckInPolicy.validate(to: coordinate, from: here, at: now) == 0)
        let farther = location(at: now, latitude: 35.001)
        #expect(throws: VisitCheckInError.self) {
            try VisitCheckInPolicy.validate(to: coordinate, from: farther, at: now)
        }
    }

    @Test func invalidStaleInaccurateAndDeniedLocationCannotCheckIn() throws {
        let now = Date()
        #expect(throws: VisitCheckInError.staleLocation) {
            try VisitCheckInPolicy.validate(to: coordinate,
                                            from: location(at: now.addingTimeInterval(-31)), at: now)
        }
        #expect(throws: VisitCheckInError.staleLocation) {
            try VisitCheckInPolicy.validate(to: coordinate,
                                            from: location(at: now.addingTimeInterval(6)), at: now)
        }
        #expect(try VisitCheckInPolicy.validate(to: coordinate,
                                                from: location(at: now.addingTimeInterval(-30), accuracy: 50),
                                                at: now) == 0)
        #expect(throws: VisitCheckInError.inaccurateLocation) {
            try VisitCheckInPolicy.validate(to: coordinate,
                                            from: location(at: now, accuracy: 51), at: now)
        }
        #expect(throws: VisitCheckInError.inaccurateLocation) {
            try VisitCheckInPolicy.validate(to: coordinate,
                                            from: location(at: now, accuracy: -1), at: now)
        }
        #expect(throws: VisitCheckInError.invalidPlace) {
            try VisitCheckInPolicy.validate(to: SpotCoordinate(latitude: 91, longitude: 139),
                                            from: location(at: now), at: now)
        }
        #expect(throws: VisitCheckInError.invalidLocation) {
            try VisitCheckInPolicy.validate(to: coordinate,
                                            from: location(at: now, latitude: 91), at: now)
        }
        #expect(VisitCheckInPolicy.authorizationError(for: .denied) == .permissionDenied)
        #expect(VisitCheckInPolicy.authorizationError(for: .restricted) == .permissionRestricted)

        let (_, context, place) = try store()
        #expect(throws: VisitCheckInError.self) {
            try SavedPlaceService().checkIn(to: place,
                                            location: location(at: now, latitude: 35.001),
                                            at: now, in: context)
        }
        #expect(place.visitLogs.isEmpty)
    }

    @Test func sameLocalDayAndRapidRepeatAreRejectedButNextDayIsAllowed() throws {
        let (container, context, place) = try store()
        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let first = Date(timeIntervalSince1970: 1_797_254_400)
        let second = first.addingTimeInterval(60)
        let tomorrow = first.addingTimeInterval(86_400)
        let service = SavedPlaceService()

        let firstLog = try service.checkIn(to: place, location: location(at: first),
                                           at: first, timeZone: tokyo, in: context)
        #expect(firstLog.date == first)
        #expect(firstLog.localDayID == VisitCheckInPolicy.localDayID(for: first, timeZone: tokyo))
        let reader = ModelContext(container)
        let reopened = try #require(try reader.fetch(FetchDescriptor<SavedPlace>()).first)
        #expect(throws: VisitCheckInError.visitedToday) {
            try service.checkIn(to: reopened, location: location(at: second),
                                at: second, timeZone: tokyo, in: reader)
        }
        #expect(place.visitLogs.count == 1)
        try service.checkIn(to: reopened, location: location(at: tomorrow),
                            at: tomorrow, timeZone: tokyo, in: reader)
        #expect(reopened.visitLogs.count == 2)
    }

    @Test func persistedLocalDateRemainsStableWhenTimeZoneChanges() throws {
        let (_, context, place) = try store()
        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let honolulu = try #require(TimeZone(identifier: "Pacific/Honolulu"))
        let first = try #require(ISO8601DateFormatter().date(from: "2026-12-14T14:30:00Z"))
        let afterMidnightInTokyo = first.addingTimeInterval(3_600)
        let service = SavedPlaceService()
        let log = try service.checkIn(to: place, location: location(at: first),
                                      at: first, timeZone: tokyo, in: context)
        #expect(log.localDayID == "2026-12-14")
        #expect(VisitCheckInPolicy.visitedToday(place.visitLogs, at: first, timeZone: tokyo))

        // The new zone still sees 14 December; crossing midnight in Tokyo permits a new visit there.
        #expect(throws: VisitCheckInError.visitedToday) {
            try service.checkIn(to: place, location: location(at: afterMidnightInTokyo),
                                at: afterMidnightInTokyo, timeZone: honolulu, in: context)
        }
        let second = try service.checkIn(to: place, location: location(at: afterMidnightInTokyo),
                                         at: afterMidnightInTokyo, timeZone: tokyo, in: context)
        #expect(log.localDayID == "2026-12-14")
        #expect(second.localDayID == "2026-12-15")
        #expect(place.visitLogs.count == 2)
    }

    @Test func historicalVisitWithoutDayIDRemainsReadableAndBlocksToday() throws {
        let (_, context, place) = try store()
        let now = Date()
        let historical = VisitLog(date: now, place: place)
        context.insert(historical)
        place.visitLogs.append(historical)
        try context.save()
        #expect(historical.localDayID == nil)
        #expect(place.isVisited)
        #expect(throws: VisitCheckInError.visitedToday) {
            try SavedPlaceService().checkIn(to: place, location: location(at: now), at: now, in: context)
        }
    }
}
