import Foundation
import Testing
@testable import SeichiTabi

struct RoutePlanningTests {
    private typealias Problem = RoutePlanningProblem
    private typealias Outcome = RoutePlanner.Outcome
    private typealias Matrix = [String: [String: Problem.TravelTime]]

    @Test(arguments: [0, 9 * 60 + 37, 12 * 60, 23 * 60 + 59], ["en_GB", "en_US"])
    func routeClockPreservesWallClockMinutesAcrossPickerAndSummary(minute: Int, localeID: String) throws {
        let pickerValue = RouteClock.date(for: minute)
        let locale = Locale(identifier: localeID)
        let summary = RouteClock.summary(for: minute, locale: locale)
        let expectedFormat = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: .gmt)
        let displayedDate = try expectedFormat.parseStrategy.parse(summary)

        #expect(RouteClock.minute(of: pickerValue) == minute)
        #expect(RouteClock.minute(of: displayedDate) == minute)
    }

    @Test func routeDraftDefaultsAndTimeZoneChangesPreserveTripDateAndMinutes() throws {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
        var draft = RoutePlanningDraft(tripDate: date, candidates: [
            .init(name: "Shrine", coordinate: .init(latitude: 35, longitude: 139))
        ], deviceTimeZone: .gmt)

        #expect(draft.start.choice == .unselected)
        #expect(draft.finish.choice == .unselected)
        #expect(draft.hours.opensAt == nil)
        #expect(draft.hours.closesAt == nil)
        #expect(draft.timeZone == .gmt)
        let candidate = try #require(draft.candidates.first)
        #expect(!candidate.isRequired)
        #expect(candidate.priority == .normal)
        #expect(candidate.duration == 15)
        #expect(!candidate.hasVisitWindow)
        #expect(candidate.visitHours.opensAt == nil)

        draft.hours = .init(opensAt: 540, closesAt: 1_080)
        draft.timeZone = tokyo
        #expect(draft.tripDate == date)
        #expect(draft.dateDisplayTimeZone == .gmt)
        #expect(draft.hours.opensAt == 540)
        #expect(draft.hours.closesAt == 1_080)
    }

    @Test func routeDraftValidatesTimeRangesAndStayDuration() {
        #expect(!RoutePlanningDraft.Hours(opensAt: 0, closesAt: 1_439).hasInvalidOrder)
        #expect(!RoutePlanningDraft.Hours(opensAt: 60).hasInvalidOrder)
        #expect(RoutePlanningDraft.Hours(opensAt: -1, closesAt: 60).hasInvalidOrder)
        #expect(RoutePlanningDraft.Hours(opensAt: 0, closesAt: 1_440).hasInvalidOrder)
        #expect(RoutePlanningDraft.Hours(opensAt: 60, closesAt: 60).hasInvalidOrder)
        #expect(RoutePlanningDraft.Hours(opensAt: 60, closesAt: 59).hasInvalidOrder)

        var candidate = RoutePlanningDraft.Candidate(name: "A", coordinate: .init(latitude: 0, longitude: 0))
        candidate.hasVisitWindow = true
        candidate.visitHours = .init(opensAt: 660, closesAt: 600)
        #expect(candidate.visitHours.hasInvalidOrder)
        candidate.durationText = " 20 "
        #expect(candidate.duration == 20)
        for input in ["", "0", "-1", "1.5", "abc"] {
            candidate.durationText = input
            #expect(candidate.duration == nil)
        }
    }

    @Test func roundTripFollowsStartAndLeavesItsVisitConstraintsIndependent() {
        let shrine = RoutePlanningDraft.Candidate(name: "Shrine", coordinate: .init(latitude: 35, longitude: 139))
        let invalid = RoutePlanningDraft.Candidate(name: "Invalid", coordinate: .init(latitude: 91, longitude: 139))
        var draft = RoutePlanningDraft(tripDate: Date(), candidates: [shrine, invalid])
        draft.finish.choice = .returnToStart
        #expect(draft.name(for: draft.resolvedFinish) == nil)

        draft.start.choice = .spot(shrine.id)
        #expect(draft.resolvedFinish.choice == .spot(shrine.id))
        #expect(draft.name(for: draft.resolvedFinish) == "Shrine")
        draft.candidates[0].isRequired = true
        draft.candidates[0].durationText = "25"

        draft.start.choice = .spot(invalid.id)
        #expect(draft.name(for: draft.resolvedFinish) == nil)

        draft.start.choice = .custom
        draft.start.name = " Station "
        draft.start.latitude = "35"
        draft.start.longitude = "181"
        #expect(draft.name(for: draft.resolvedFinish) == nil)

        draft.start.longitude = "139"
        #expect(draft.name(for: draft.resolvedFinish) == "Station")
        #expect(draft.resolvedFinish.customCoordinate == .init(latitude: 35, longitude: 139))
        #expect(draft.candidates[0].isRequired)
        #expect(draft.candidates[0].duration == 25)
    }

    @Test func endpointImportsCoordinatesAndOnlyFillsAnEmptyName() {
        let station = SpotCoordinate(latitude: 35, longitude: 139)
        let secondPin = SpotCoordinate(latitude: -33.86, longitude: 151.21)
        var draft = RoutePlanningDraft(tripDate: Date(), candidates: [])
        draft.start.choice = .custom
        draft.finish.choice = .custom
        draft.start.name = "  "

        draft.start.applyImportedLocation(coordinate: station, name: "Station")
        #expect(draft.start.name == "Station")
        #expect(draft.start.customCoordinate == station)
        #expect(draft.finish.customCoordinate == nil)

        draft.start.name = "Meet here"
        draft.start.applyImportedLocation(coordinate: secondPin, name: "New Pin")
        #expect(draft.start.name == "Meet here")
        #expect(draft.start.customCoordinate == secondPin)

        draft.finish.applyImportedLocation(coordinate: station, name: nil)
        #expect(draft.finish.name.isEmpty)
        #expect(draft.finish.customCoordinate == station)
        #expect(draft.start.customCoordinate == secondPin)
        #expect(draft.candidates.isEmpty)
    }

    @Test func walkingSnapshotEnforcesCapAndKeepsRequiredStopsInScope() throws {
        let candidates = (0..<6).map { index in
            RoutePlanningDraft.Candidate(name: "Stop \(index)", coordinate: .init(latitude: 35, longitude: 139))
        }
        var draft = walkingDraft(candidates: candidates)
        let allParticipateByDefault = draft.candidates.allSatisfy(\.participates)
        #expect(allParticipateByDefault)
        #expect(throws: RoutePlanningSnapshot.ValidationError(issues: [.tooManyCandidates])) {
            try RoutePlanningSnapshot(draft: draft)
        }

        draft.candidates[0].isIncluded = false
        draft.candidates[0].isRequired = true
        draft.candidates[5].isIncluded = false
        let snapshot = try RoutePlanningSnapshot(draft: draft)
        #expect(snapshot.stops.count == 5)
        #expect(snapshot.stops.first?.id == candidates[0].id.uuidString)
        #expect(snapshot.stops.first?.isRequired == true)
        #expect(snapshot.locationsByID[candidates[5].id.uuidString] == nil)
        #expect(snapshot.legs.count == 31)
    }

    @Test func walkingSnapshotReportsFieldErrorsBeforeRequestingEstimates() throws {
        var invalid = RoutePlanningDraft.Candidate(name: "Invalid", coordinate: .init(latitude: 91, longitude: 0))
        invalid.durationText = "0"
        invalid.hasVisitWindow = true
        invalid.visitHours.opensAt = 540
        var draft = walkingDraft(candidates: [invalid])
        draft.hours.opensAt = nil
        draft.finish.name = "  "
        #expect(throws: RoutePlanningSnapshot.ValidationError(issues: [
            .missingDeparture, .invalidFinish, .invalidCoordinate(invalid.id),
            .invalidDuration(invalid.id), .incompleteVisitWindow(invalid.id)
        ])) { try RoutePlanningSnapshot(draft: draft) }

        draft.hours = .init(opensAt: 541, closesAt: 540)
        draft.finish.name = "Finish"
        draft.candidates[0].visitHours.closesAt = 539
        #expect(throws: RoutePlanningSnapshot.ValidationError(issues: [
            .invalidTripWindow, .invalidCoordinate(invalid.id), .invalidDuration(invalid.id), .invalidVisitWindow(invalid.id)
        ])) { try RoutePlanningSnapshot(draft: draft) }

        draft.hours = .init(opensAt: 540, closesAt: 600)
        draft.candidates[0].isIncluded = false
        let snapshot = try RoutePlanningSnapshot(draft: draft)
        #expect(snapshot.stops.isEmpty)
        #expect(snapshot.legs == [.init(from: snapshot.start.id, to: snapshot.finish.id)])
        #expect(try itinerary(RoutePlanner.exact(snapshot.problem(
            travelTimes: [snapshot.start.id: [snapshot.finish.id: .minutes(15)]]
        ))).endArrival == 555)
    }

    @Test func walkingSnapshotReusesSpotIdentityAcrossEndpointAndVisitRoles() throws {
        let candidate = RoutePlanningDraft.Candidate(name: "Start Shrine", coordinate: .init(latitude: 35, longitude: 139))
        var draft = walkingDraft(candidates: [candidate])
        draft.start.choice = .spot(candidate.id)
        draft.finish.choice = .returnToStart
        draft.candidates[0].isRequired = true
        let snapshot = try RoutePlanningSnapshot(draft: draft)
        #expect(snapshot.start.id == snapshot.finish.id)
        #expect(snapshot.start.id == snapshot.stops.first?.id)
        #expect(snapshot.legs.isEmpty)
        let result = try itinerary(RoutePlanner.exact(snapshot.problem(travelTimes: [:])))
        #expect(result.visits.count == 1)
        #expect(result.travelMinutes == 0)
        #expect(result.endArrival == 555)
    }

    @Test func matrixOnlyRequiresArcsTheSolverCanUse() throws {
        let a = Problem.Stop(id: "A", duration: 1, isRequired: true)
        let b = Problem.Stop(id: "B", duration: 1)
        var matrix: Matrix = [
            "start": ["A": .minutes(1), "B": .unreachable, "end": .minutes(1)],
            "A": ["B": .minutes(1), "end": .minutes(1)],
            "B": ["A": .minutes(15), "end": .minutes(1)]
        ]
        func makeProblem(_ travelTimes: Matrix) throws -> Problem {
            try Problem(startID: "start", endID: "end", window: .init(opensAt: 0, closesAt: 5),
                        stops: [a, b], travelTimes: travelTimes)
        }
        #expect(try itinerary(RoutePlanner.exact(makeProblem(matrix))).visits.map(\.stopID) == ["A", "B"])

        matrix["B"]?["A"] = nil
        #expect(throws: Problem.InputError.missingTravelTime(from: "B", to: "A")) { try makeProblem(matrix) }
        matrix["B"]?["A"] = .unreachable
        matrix["A"]?["A"] = .minutes(1)
        #expect(throws: Problem.InputError.invalidTravelTime(from: "A", to: "A")) { try makeProblem(matrix) }
    }

    @Test func interactionExampleWaitsOmitsAStopAndReplans() throws {
        // Matches the fixed sample in changes/route-planning-interaction.md.
        let travel: Matrix = [
            "S": ["A": .minutes(10), "B": .minutes(18), "F": .minutes(20)],
            "A": ["S": .minutes(11), "B": .minutes(8), "F": .minutes(12)],
            "B": ["S": .minutes(17), "A": .minutes(20), "F": .minutes(10)],
            "F": ["S": .minutes(20), "A": .minutes(13), "B": .minutes(11)]
        ]
        let required = Problem.Stop(id: "A", window: .init(opensAt: 565, closesAt: 590), isRequired: true)
        let limited = Problem.Stop(id: "B", window: .init(opensAt: 540, closesAt: 575), duration: 10, priority: .low)
        let unrestricted = Problem.Stop(id: "B", duration: 10, priority: .low)
        func sample(optional: Problem.Stop, deadline: Int = 610, matrix: Matrix = travel) throws -> Problem {
            try Problem(startID: "S", endID: "F", window: .init(opensAt: 540, closesAt: deadline),
                        stops: [required, optional], travelTimes: matrix)
        }
        let requiredVisit = RouteItinerary.Visit(stopID: "A", arrival: 550, visitStart: 565, departure: 580)
        let initial = RouteItinerary(visits: [requiredVisit], endArrival: 592, score: 2,
                                     travelMinutes: 22, waitingMinutes: 15, visitingMinutes: 15)
        #expect(try RoutePlanner.exact(sample(optional: limited)) == .found(initial))

        let optionalVisit = RouteItinerary.Visit(stopID: "B", arrival: 588, visitStart: 588, departure: 598)
        let revised = RouteItinerary(visits: [requiredVisit, optionalVisit], endArrival: 608, score: 3,
                                     travelMinutes: 28, waitingMinutes: 15, visitingMinutes: 25)
        #expect(try RoutePlanner.exact(sample(optional: unrestricted)) == .found(revised))
        #expect(try RoutePlanner.exact(sample(optional: unrestricted, deadline: 591)) == .infeasible)

        var incomplete = travel
        incomplete["A"]?["F"] = nil
        #expect(throws: Problem.InputError.missingTravelTime(from: "A", to: "F")) {
            try sample(optional: limited, matrix: incomplete)
        }
        incomplete["A"]?["F"] = .unreachable
        #expect(try RoutePlanner.exact(sample(optional: limited, matrix: incomplete)) == .infeasible)
    }

    @Test func waitingAndTravelFitAtBothClosingBoundaries() throws {
        let stop = Problem.Stop(id: "A", window: .init(opensAt: 600, closesAt: 620), duration: 20, isRequired: true)
        let trip = try problem([stop], start: 580, end: 630, defaultTravel: .minutes(10))
        let expected = RouteItinerary(
            visits: [.init(stopID: "A", arrival: 590, visitStart: 600, departure: 620)],
            endArrival: 630, score: 2, travelMinutes: 20, waitingMinutes: 10, visitingMinutes: 20
        )
        #expect(RouteEvaluator(problem: trip).evaluate(order: ["A"]) == expected)
        #expect(RoutePlanner.greedy(trip) == .found(expected))
        #expect(RoutePlanner.exact(trip) == .found(expected))
    }

    @Test func cannotOverrunWindowOrTripDeadline() throws {
        let a = Problem.Stop(id: "A", window: .init(opensAt: 600, closesAt: 620), duration: 20, isRequired: true)
        let missesClosing = try problem([a], start: 591, end: 630, defaultTravel: .minutes(10))
        let missesEnd = try problem([a], start: 580, end: 629, defaultTravel: .minutes(10))
        for trip in [missesClosing, missesEnd] {
            #expect(RouteEvaluator(problem: trip).evaluate(order: ["A"]) == nil)
            #expect(RoutePlanner.greedy(trip) == .heuristicFoundNoItinerary)
            #expect(RoutePlanner.exact(trip) == .infeasible)
        }
    }

    @Test func evaluatorRejectsMissingRequiredStopsDuplicatesAndUnknownIDs() throws {
        let a = Problem.Stop(id: "A", duration: 1, isRequired: true)
        let trip = try problem([a], end: 10)
        let evaluator = RouteEvaluator(problem: trip)
        for order in [[], ["A", "A"], ["A", "unknown"]] {
            #expect(evaluator.evaluate(order: order) == nil)
        }
        let b = Problem.Stop(id: "B", window: .init(opensAt: 0, closesAt: 1), duration: 1, isRequired: true)
        let c = Problem.Stop(id: "C", window: b.window, duration: 1, isRequired: true)
        let conflict = try problem([b, c])
        #expect(RoutePlanner.exact(conflict) == .infeasible)
    }

    @Test func emptyCandidatesCanFinishDirectlyOrAtTheStartingPoint() throws {
        let direct = try problem([], end: 5, defaultTravel: .minutes(5))
        let expected = RouteItinerary(visits: [], endArrival: 5, score: 0, travelMinutes: 5, waitingMinutes: 0, visitingMinutes: 0)
        #expect(RoutePlanner.exact(direct) == .found(expected))
        #expect(RoutePlanner.greedy(direct) == .found(expected))

        let roundTrip = try Problem(startID: "home", endID: "home", window: .init(opensAt: 7, closesAt: 8),
                                    stops: [], travelTimes: [:])
        #expect(try itinerary(RoutePlanner.exact(roundTrip)).endArrival == 7)

        let disconnected = try problem([], defaultTravel: .unreachable)
        #expect(RoutePlanner.exact(disconnected) == .infeasible)
        #expect(RoutePlanner.greedy(disconnected) == .heuristicFoundNoItinerary)
    }

    @Test func exactCanReachTheEndViaAnOptionalStopWhenTheDirectLegIsTooLong() throws {
        let a = Problem.Stop(id: "A", duration: 1, isRequired: true)
        let b = Problem.Stop(id: "B", duration: 1)
        let trip = try problem([b, a], end: 5, defaultTravel: .unreachable) { matrix in
            matrix["start"]?["A"] = .minutes(1)
            matrix["A"]?["B"] = .minutes(1)
            matrix["A"]?["end"] = .minutes(12)
            matrix["B"]?["end"] = .minutes(1)
        }
        let result = try itinerary(RoutePlanner.exact(trip))
        #expect(result.visits.map(\.stopID) == ["A", "B"])
        #expect(result.endArrival == 5)
        #expect(RouteEvaluator(problem: trip).evaluate(order: ["B", "A"]) == nil)
    }

    @Test func greedyMissesARequiredOrderingThatExactCanFind() throws {
        let a = Problem.Stop(id: "A", window: .init(opensAt: 0, closesAt: 8), duration: 2, isRequired: true)
        let b = Problem.Stop(id: "B", window: .init(opensAt: 0, closesAt: 10), duration: 2, isRequired: true)
        let trip = try problem([a, b], end: 12) { matrix in
            matrix["A"]?["B"] = .minutes(8)
            matrix["B"]?["A"] = .minutes(2)
        }
        #expect(RoutePlanner.greedy(trip) == .heuristicFoundNoItinerary)
        let result = try itinerary(RoutePlanner.exact(trip))
        #expect(result.visits.map(\.stopID) == ["B", "A"])
        #expect(result.endArrival == 6)
    }

    @Test func exactMaximizesScoreThenFinishesEarlierThenUsesStableIDs() throws {
        let high = Problem.Stop(id: "High", duration: 4, priority: .high)
        let a = Problem.Stop(id: "A", duration: 2)
        let b = Problem.Stop(id: "B", duration: 2)
        let trip = try problem([high, b, a], end: 4)
        let result = try itinerary(RoutePlanner.exact(trip))
        #expect(result.visits.map(\.stopID) == ["A", "B"])
        #expect(result.score == 4)

        let finishesEarlier = try problem([a, b], end: 6) { matrix in
            matrix["A"]?["B"] = .minutes(2)
        }
        let earlier = try itinerary(RoutePlanner.exact(finishesEarlier))
        #expect(earlier.visits.map(\.stopID) == ["B", "A"])
        #expect(earlier.endArrival == 4)
    }

    @Test func greedyCountsWaitingInRewardPerMinute() throws {
        let a = Problem.Stop(id: "A", window: .init(opensAt: 4, closesAt: 5), duration: 1, priority: .high)
        let b = Problem.Stop(id: "B", duration: 2)
        let trip = try problem([a, b], end: 5)
        #expect(try itinerary(RoutePlanner.greedy(trip)).visits.map(\.stopID) == ["B", "A"])
    }

    @Test func malformedInputsAreDistinctFromUnreachableAndLargeInputs() throws {
        let a = Problem.Stop(id: "A")
        #expect(throws: Problem.InputError.duplicateStopID("A")) { try problem([a, a]) }
        #expect(throws: Problem.InputError.invalidTripWindow) { try problem([], start: 23 * 60, end: 60) }
        #expect(throws: Problem.InputError.invalidStopWindow("A")) {
            try problem([.init(id: "A", window: .init(opensAt: 690, closesAt: 660))])
        }
        #expect(throws: Problem.InputError.invalidStopDuration("A")) { try problem([.init(id: "A", duration: 0)]) }
        #expect(throws: Problem.InputError.missingTravelTime(from: "start", to: "end")) {
            try problem([]) { $0["start"]?["end"] = nil }
        }
        #expect(throws: Problem.InputError.invalidTravelTime(from: "start", to: "end")) {
            try problem([]) { $0["start"]?["end"] = .minutes(-1) }
        }
        #expect(RoutePlanner.exact(try problem([], defaultTravel: .minutes(Int.max))) == .infeasible)
        let large = try problem((0...RoutePlanner.exactStopLimit).map { .init(id: String($0)) })
        #expect(RoutePlanner.exact(large) == .exactLimitExceeded(maximum: 9))
        #expect(try itinerary(RoutePlanner.greedy(large)).visits.count == 10)
    }

    @Test func compareGreedyWithExactOnFixedSamples() throws {
        let clock = ContinuousClock()
        for count in [0, 3, 6, 9] {
            var exactFeasible = 0
            var greedyFound = 0
            for sample in 0..<3 {
                let trip = try sampleProblem(count: count, sample: sample)
                let greedyStart = clock.now
                let greedy = RoutePlanner.greedy(trip)
                let greedyTime = greedyStart.duration(to: clock.now)
                let exactStart = clock.now
                let exact = RoutePlanner.exact(trip)
                let exactTime = exactStart.duration(to: clock.now)
                let evaluation = RouteEvaluator(problem: trip)
                var gap: Double?

                if case .found(let optimal) = exact {
                    exactFeasible += 1
                    #expect(evaluation.evaluate(order: optimal.visits.map(\.stopID)) == optimal)
                } else {
                    #expect(exact == .infeasible)
                }
                if case .found(let baseline) = greedy {
                    greedyFound += 1
                    let optimal = try itinerary(exact)
                    #expect(evaluation.evaluate(order: baseline.visits.map(\.stopID)) == baseline)
                    #expect(baseline.score <= optimal.score)
                    if baseline.score == optimal.score { #expect(baseline.endArrival >= optimal.endArrival) }
                    if optimal.score > 0 { gap = Double(optimal.score - baseline.score) / Double(optimal.score) }
                } else {
                    #expect(greedy == .heuristicFoundNoItinerary)
                }
                print("Route planning n=\(count) sample=\(sample) greedy \(metrics(greedy)) time=\(greedyTime) "
                      + "exact \(metrics(exact)) time=\(exactTime) scoreGap=\(gap.map { String($0) } ?? "n/a")")
            }
            print("Route planning n=\(count) greedy found \(greedyFound)/3, exact feasible \(exactFeasible)/3")
        }
    }

    private func sampleProblem(count: Int, sample: Int) throws -> Problem {
        let stops = (0..<count).map { index in
            let opening = (index * 11 + sample * 7) % 50
            let window = sample == 0 ? nil : Problem.TimeWindow(opensAt: opening, closesAt: opening + 18)
            return Problem.Stop(id: String(index), window: window, duration: 4 + index % 4,
                                isRequired: sample != 0 && index % 4 == 0,
                                priority: Problem.Priority(rawValue: 1 + (index + sample) % 3) ?? .normal)
        }
        let ids = ["start"] + stops.map(\.id) + ["end"]
        return try problem(stops, end: sample == 0 ? 200 : 75) { matrix in
            for (row, from) in ids.enumerated() {
                for (column, to) in ids.enumerated() where row != column {
                    let cost = (row * 13 + column * 7 + sample * 5) % 17
                    matrix[from]?[to] = sample == 2 && cost == 0 ? .unreachable : .minutes(cost)
                }
            }
        }
    }

    private func walkingDraft(candidates: [RoutePlanningDraft.Candidate]) -> RoutePlanningDraft {
        var draft = RoutePlanningDraft(tripDate: Date(), candidates: candidates, deviceTimeZone: .gmt)
        draft.hours = .init(opensAt: 540, closesAt: 600)
        draft.start = .init(choice: .custom, name: "Start", latitude: "35", longitude: "139")
        draft.finish = .init(choice: .custom, name: "Finish", latitude: "35.1", longitude: "139")
        return draft
    }

    private func problem(_ stops: [Problem.Stop], start: Int = 0, end: Int = 300,
                         defaultTravel: Problem.TravelTime = .minutes(0),
                         modify: (inout Matrix) -> Void = { _ in }) throws -> Problem {
        let ids = ["start"] + Array(Set(stops.map(\.id))) + ["end"]
        var matrix: Matrix = [:]
        for from in ids {
            matrix[from] = Dictionary(uniqueKeysWithValues: ids.filter { $0 != from }.map { ($0, defaultTravel) })
        }
        modify(&matrix)
        return try Problem(startID: "start", endID: "end", window: .init(opensAt: start, closesAt: end),
                           stops: stops, travelTimes: matrix)
    }

    private func itinerary(_ outcome: Outcome, sourceLocation: SourceLocation = #_sourceLocation) throws -> RouteItinerary {
        guard case .found(let result) = outcome else {
            Issue.record("Expected itinerary, got \(outcome)", sourceLocation: sourceLocation)
            throw MissingItinerary()
        }
        return result
    }

    private struct MissingItinerary: Error {}

    private func metrics(_ outcome: Outcome) -> String {
        guard case .found(let result) = outcome else { return String(describing: outcome) }
        return "score=\(result.score) stops=\(result.visits.count) travel=\(result.travelMinutes)min"
    }
}
