import SwiftUI

struct RoutePlanningResultView: View {
    let result: RoutePlanningViewModel.Result
    let isStale: Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    private var snapshot: RoutePlanningSnapshot { result.snapshot }
    private var itinerary: RouteItinerary { result.itinerary }
    private var visitedIDs: Set<String> { Set(itinerary.visits.map(\.stopID)) }
    private var omittedStops: [RoutePlanningProblem.Stop] {
        snapshot.stops.filter { !$0.isRequired && !visitedIDs.contains($0.id) }
    }

    var body: some View {
        List {
            if isStale {
                Section {
                    Label("This route uses earlier constraints. Generate a new route to update it.",
                          systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                LabeledContent("Trip Date") {
                    Text(verbatim: Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale,
                                                    timeZone: snapshot.dateDisplayTimeZone).format(snapshot.tripDate))
                }
                LabeledContent("Time Zone", value: snapshot.timeZone.identifier.replacingOccurrences(of: "_", with: " "))
                LabeledContent("Walking") { duration(itinerary.travelMinutes) }
                LabeledContent("Waiting") { duration(itinerary.waitingMinutes) }
                LabeledContent("Visiting") { duration(itinerary.visitingMinutes) }
                LabeledContent("Time Before Deadline") { duration(snapshot.window.closesAt - itinerary.endArrival) }
            } header: {
                Text("Estimated Walking Itinerary")
            } footer: {
                Link("© OpenStreetMap contributors", destination: URL(string: "https://www.openstreetmap.org/copyright")!)
            }

            Section("Start") {
                Text(snapshot.start.name).font(.headline)
                LabeledContent("Departure") { time(snapshot.window.opensAt) }
            }

            ForEach(Array(itinerary.visits.enumerated()), id: \.element.stopID) { index, visit in
                if let location = snapshot.locationsByID[visit.stopID] {
                    Section {
                        Text(location.name).font(.headline)
                        LabeledContent("Walking from Previous Location") {
                            duration(visit.arrival - previousDeparture(before: index))
                        }
                        LabeledContent("Arrival") { time(visit.arrival) }
                        if visit.visitStart > visit.arrival {
                            LabeledContent("Wait") { duration(visit.visitStart - visit.arrival) }
                        }
                        LabeledContent("Start Visit") { time(visit.visitStart) }
                        LabeledContent("Stay Duration") { duration(visit.departure - visit.visitStart) }
                        LabeledContent("Departure") { time(visit.departure) }
                    } header: {
                        Text("Stop \(index + 1)")
                    }
                }
            }

            Section("Finish") {
                Text(snapshot.finish.name).font(.headline)
                LabeledContent("Walking from Previous Location") {
                    duration(itinerary.endArrival - previousDeparture(before: itinerary.visits.count))
                }
                LabeledContent("Arrival") { time(itinerary.endArrival) }
                LabeledContent("Latest Arrival") { time(snapshot.window.closesAt) }
            }

            if !omittedStops.isEmpty {
                Section("Optional Stops Not Included") {
                    ForEach(omittedStops, id: \.id) { stop in
                        if let location = snapshot.locationsByID[stop.id] {
                            Text(location.name)
                        }
                    }
                }
            }
        }
        .navigationTitle("Walking Route")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Edit Constraints") { dismiss() }
            }
        }
    }

    private func previousDeparture(before index: Int) -> Int {
        index == 0 ? snapshot.window.opensAt : itinerary.visits[index - 1].departure
    }

    private func time(_ minute: Int) -> Text {
        Text(verbatim: RouteClock.summary(for: minute, locale: locale))
    }

    private func duration(_ minutes: Int) -> Text {
        Text("\(minutes) min")
    }
}
