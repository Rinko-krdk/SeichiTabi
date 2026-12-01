//
//  ActivePilgrimageDashboard.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/7/9.
//
import SwiftUI
import SwiftData

struct ActivePilgrimageDashboard: View {
    @Environment(OngoingViewModel.self) private var viewModel
    @Environment(\.modelContext) private var modelContext
    let plan: PilgrimagePlan
    @State private var showMap = false
    @State private var confirmCompletion = false
    @State private var checkInError: String?

    private var totalCount: Int {
        plan.spots.count
    }

    private var nextUnvisitedSpot: PilgrimageSpot? {
        plan.spots.first { !$0.isVisited }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                
                Text(plan.animeTitle)
                    .font(.title2)
                    .fontWeight(.bold)

                Label(plan.destination, systemImage: "mappin.and.ellipse")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                mapSection

                PlanProgressView(spots: plan.spots)

                nextSpotView

                spotCheckInList

                Button {
                    viewModel.stopPilgrimage()
                } label: {
                    Label("Stop Pilgrimage", systemImage: "pause.fill")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                Text("You can resume from Ready. Your progress stays with this plan.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Complete Pilgrimage", systemImage: "flag.checkered") {
                        confirmCompletion = true
                    }
                } label: {
                    Label("Pilgrimage Actions", systemImage: "ellipsis.circle")
                }
            }
        }
        .confirmationDialog("Complete this pilgrimage?", isPresented: $confirmCompletion, titleVisibility: .visible) {
            Button("Complete Pilgrimage") {
                viewModel.completePilgrimage(plan, in: modelContext)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This plan will move to History, even if some spots haven't been visited.")
        }
        .operationError("Couldn't Check In", message: $checkInError)
        .fullScreenCover(isPresented: $showMap) {
            NavigationStack {
                PlanMapDetailView(spots: plan.spots, showsVisitStatus: true)
            }
        }
    }

    private var mapSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Your Spots").font(.headline)
                Spacer()
                Button { showMap = true } label: {
                    Label("Expand Map", systemImage: "arrow.up.left.and.arrow.down.right")
                        .font(.subheadline)
                        .frame(minHeight: 44)
                }
            }
            PlanMapView(spots: plan.spots, showsVisitStatus: true)
                .frame(height: 260)
                .clipShape(RoundedRectangle(cornerRadius: 18))
        }
    }

    @ViewBuilder
    private var nextSpotView: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Next Spot")
                .font(.headline)

            if totalCount == 0 {
                Text("There are no spots in the plan")
                    .foregroundStyle(.secondary)
            } else if let nextUnvisitedSpot {
                Text(nextUnvisitedSpot.name)
                    .font(.title3)
                    .fontWeight(.semibold)

                Text(nextUnvisitedSpot.address)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                Text("All the spots have been visited")
                    .foregroundStyle(.green)
            }
        }
        .padding()
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private var spotCheckInList: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Spot Check-in")
                .font(.headline)

            ForEach(plan.spots) { spot in
                HStack {
                    VStack(alignment: .leading) {
                        Text(spot.name)
                            .font(.headline)

                        Text(spot.address)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        if spot.isVisited {
                            Label("Visited", systemImage: "checkmark.circle.fill")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }

                    Spacer()

                    if !spot.isVisited {
                        Button {
                            do {
                                try VisitLogSaveService().save(for: spot, in: modelContext)
                            } catch {
                                checkInError = "Please tap Check In to try again.\n\(error.localizedDescription)"
                            }
                        } label: {
                            Text("Check In")
                                .frame(minHeight: 44)
                        }
                        .accessibilityLabel("Check in: \(spot.name)")
                    }
                }
                .padding()
                .background(Color(.systemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 16))
            }
        }
    }
}
