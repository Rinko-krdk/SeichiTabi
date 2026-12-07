import Foundation
import Testing
@testable import SeichiTabi

@MainActor
struct GroupedRoutePreviewTests {
    private func draft(date: String, displayZone: String, tripZone: String) -> RoutePlanningDraft {
        let candidates = [
            RoutePlanningDraft.Candidate(name: "Shrine", coordinate: .init(latitude: 35.1, longitude: 139.1)),
            RoutePlanningDraft.Candidate(name: "Park", coordinate: .init(latitude: 35.2, longitude: 139.2)),
            RoutePlanningDraft.Candidate(name: "Museum", coordinate: .init(latitude: 35.3, longitude: 139.3))
        ]
        var draft = RoutePlanningDraft(tripDate: ISO8601DateFormatter().date(from: date)!, candidates: candidates,
                                      deviceTimeZone: TimeZone(identifier: displayZone)!)
        draft.timeZone = TimeZone(identifier: tripZone)!
        draft.start.choice = .spot(candidates[0].id)
        draft.finish.choice = .spot(candidates[2].id)
        draft.hours = .init(opensAt: 9 * 60, closesAt: 18 * 60)
        return draft
    }

    @Test func usesDisplayedCalendarDayInTripTimeZone() throws {
        var draft = draft(date: "2026-12-06T02:00:00Z", displayZone: "America/Los_Angeles", tripZone: "Asia/Tokyo")
        draft.candidates[0].hasVisitWindow = true
        draft.candidates[0].visitHours = .init(opensAt: 8 * 60, closesAt: 10 * 60)
        let input = try GroupedRoutePreview.Input(snapshot: .init(draft: draft))
        #expect(input.referenceDate == ISO8601DateFormatter().date(from: "2026-12-05T08:00:00+09:00"))
        #expect(input.request.departure == 60)
        #expect(input.request.deadline == 600)
        #expect(input.request.spots[0].stop.window?.closesAt == 120)
        #expect(input.request.fetchGeometry == false)
    }

    @Test func daylightSavingUsesElapsedMinutesAndRejectsInvalidTimes() throws {
        var spring = draft(date: "2026-03-08T16:00:00Z", displayZone: "America/New_York", tripZone: "America/New_York")
        spring.hours = .init(opensAt: 60, closesAt: 240)
        let input = try GroupedRoutePreview.Input(snapshot: .init(draft: spring))
        #expect(input.request.deadline == 120)
        spring.hours.opensAt = 150
        #expect(throws: GroupedRoutePreview.TimeError.unavailableLocalTime) {
            try GroupedRoutePreview.Input(snapshot: .init(draft: spring))
        }
        var fall = draft(date: "2026-11-01T17:00:00Z", displayZone: "America/New_York", tripZone: "America/New_York")
        fall.hours = .init(opensAt: 30, closesAt: 150)
        #expect(try GroupedRoutePreview.Input(snapshot: .init(draft: fall)).request.deadline == 180)
        fall.hours.opensAt = 90
        #expect(throws: GroupedRoutePreview.TimeError.unavailableLocalTime) {
            try GroupedRoutePreview.Input(snapshot: .init(draft: fall))
        }
    }

    @Test func timelineKeepsPendingStopsAndUsesBufferedDepartureAndActualEndpoints() async throws {
        let draft = draft(date: "2026-12-05T12:00:00Z", displayZone: "Asia/Tokyo", tripZone: "Asia/Tokyo")
        let preview = try GroupedRoutePreview.Input(snapshot: .init(draft: draft))
        let request = preview.request
        var input = GlobalScheduleEvaluator.Input(
            sessionID: UUID(), referenceDate: preview.referenceDate, timeZoneIdentifier: "Asia/Tokyo",
            spots: request.spots, clusters: request.spots.enumerated().map { index, spot in
                .init(id: String(index), spotIDs: [spot.stop.id])
            }, start: request.start, end: request.end, departure: 0, deadline: request.deadline,
            walking: [:], bufferMinutes: 5
        )
        let broker = TransitCostBroker(provider: SimulatedTransitProvider(services: [:]), minimumInterval: 0, retries: 0)
        let result = try await TransitSchedulePipeline.evaluate(input, broker: broker)
        let timeline = GroupedRoutePreview.Timeline(snapshot: preview.snapshot, schedule: result)
        #expect(timeline.stages.map { $0.stops[0].name } == ["Shrine", "Park", "Museum"])
        let connection = timeline.stages[1].connection
        #expect(connection.origin.coordinate == request.spots[0].coordinate)
        #expect(connection.destination.coordinate == request.spots[1].coordinate)
        #expect(connection.departure(in: input) == input.date(20))
        #expect(connection.segment?.to == nil)
        #expect(timeline.stages[2].connection.segment == nil)
        #expect(timeline.finish.segment == nil)

        let query = try #require(connection.segment?.query)
        input.manualCosts[query.leg] = .init(seconds: 600, confirmedTiming: query.timing, confirmedAt: preview.referenceDate)
        let updated = try await TransitSchedulePipeline.evaluate(input, broker: broker, reusing: result)
        let updatedTimeline = GroupedRoutePreview.Timeline(snapshot: preview.snapshot, schedule: updated)
        #expect(updated.input.clusters == result.input.clusters)
        #expect(updatedTimeline.stages[1].connection.segment?.to == 30)
        #expect(updatedTimeline.stages[2].connection.departure(in: input) == input.date(50))
    }

    @Test func mapsUseOrderedCoordinatesAndRequestedMode() throws {
        let origin = SpotCoordinate(latitude: 35.1, longitude: 139.2)
        let destination = SpotCoordinate(latitude: -1.25, longitude: 0.0000000001)
        let apple = try #require(GroupedRoutePreview.Map.apple.url(from: origin, to: destination, walking: true))
        let google = try #require(GroupedRoutePreview.Map.google.url(from: destination, to: origin, walking: false))
        func query(_ url: URL) throws -> [String: String] {
            let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
            return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
        }
        #expect(apple.host == "maps.apple.com")
        #expect(try query(apple) == ["source": "35.1,139.2", "destination": "-1.25,0.0000000001", "mode": "walking"])
        #expect(google.scheme == "https")
        #expect(google.host == "www.google.com")
        #expect(try query(google) == ["api": "1", "origin": "-1.25,0.0000000001", "destination": "35.1,139.2", "travelmode": "transit"])
        #expect(GroupedRoutePreview.Map.apple.url(from: .init(latitude: 100, longitude: 0), to: destination, walking: true) == nil)
    }
}
