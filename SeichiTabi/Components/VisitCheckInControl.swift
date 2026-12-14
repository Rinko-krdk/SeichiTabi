import CoreLocation
import SwiftUI
import UIKit

struct VisitCheckInControl: View {
    let coordinate: SpotCoordinate
    let visits: [VisitLog]
    let onCheckIn: (CLLocation, Date) throws -> Void

    private enum LocationState {
        case locating
        case within(CLLocationDistance)
        case outside(CLLocationDistance)
        case unavailable(VisitCheckInError)
    }

    @State private var locator = CheckInLocationService()
    @State private var state: LocationState = .locating
    @State private var isSubmitting = false
    @State private var locatedAt: Date?
    @State private var completedDayID: String?
    @State private var saveError: String?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { timeline in
            VStack(alignment: .leading, spacing: 12) {
                if completedDayID == VisitCheckInPolicy.localDayID(for: timeline.date, timeZone: .current)
                    || VisitCheckInPolicy.visitedToday(visits, at: timeline.date, timeZone: .current) {
                    Label("Visited Today", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    statusContent(at: timeline.date)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task {
            if !VisitCheckInPolicy.visitedToday(visits, at: .now, timeZone: .current) { locate() }
        }
        .alert("Couldn't Check In", isPresented: Binding(
            get: { saveError != nil }, set: { if !$0 { saveError = nil } }
        )) {
            Button("OK") { saveError = nil }
        } message: {
            Text(saveError ?? "Please try again.")
        }
    }

    @ViewBuilder
    private func statusContent(at now: Date) -> some View {
        if let locatedAt, now.timeIntervalSince(locatedAt) > VisitCheckInPolicy.maximumLocationAge {
            unavailableContent(.staleLocation)
        } else {
            switch state {
            case .locating:
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Locating…").foregroundStyle(.secondary)
                }
            case .within(let distance):
                Label("Within Range · \(DistanceText.format(distance)) away", systemImage: "location.circle.fill")
                    .foregroundStyle(.green)
                Button("Check In", systemImage: "checkmark.circle.fill", action: checkIn)
                    .buttonStyle(.borderedProminent)
                    .disabled(isSubmitting)
            case .outside(let distance):
                Label("\(DistanceText.format(distance)) away", systemImage: "location.circle")
                Text("Move within \(DistanceText.format(VisitCheckInPolicy.radiusMeters)) to check in.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("Check In", systemImage: "checkmark.circle") {}
                    .buttonStyle(.borderedProminent)
                    .disabled(true)
                Button("Retry Location", systemImage: "arrow.clockwise", action: locate)
                    .buttonStyle(.bordered)
            case .unavailable(let issue):
                unavailableContent(issue)
            }
        }
    }

    @ViewBuilder
    private func unavailableContent(_ issue: VisitCheckInError) -> some View {
        Label("Location Unavailable", systemImage: "location.slash")
            .foregroundStyle(.secondary)
        Text(issue.localizedDescription).font(.footnote).foregroundStyle(.secondary)
        HStack {
            Button("Retry Location", systemImage: "arrow.clockwise", action: locate)
                .buttonStyle(.bordered)
            if issue == .permissionDenied {
                Button("Open Settings", systemImage: "gearshape") {
                    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                    UIApplication.shared.open(url)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private func locate() {
        state = .locating
        locatedAt = nil
        locator.locate { result in
            switch result {
            case .failure(let issue):
                state = .unavailable(issue)
                isSubmitting = false
            case .success(let location):
                let now = Date()
                do {
                    let distance = try VisitCheckInPolicy.distance(to: coordinate, from: location, at: now)
                    locatedAt = location.timestamp
                    state = distance <= VisitCheckInPolicy.radiusMeters
                        ? .within(distance) : .outside(distance)
                } catch let issue as VisitCheckInError {
                    state = .unavailable(issue)
                } catch {
                    state = .unavailable(.locationUnavailable)
                }
                if isSubmitting, case .within = state {
                    do {
                        try onCheckIn(location, now)
                        completedDayID = VisitCheckInPolicy.localDayID(for: now, timeZone: .current)
                    } catch {
                        saveError = error.localizedDescription
                    }
                }
                isSubmitting = false
            }
        }
    }

    private func checkIn() {
        guard !isSubmitting else { return }
        isSubmitting = true
        locate()
    }
}
