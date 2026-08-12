//
//  ActivePilgrimageDashboard.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/7/9.
//
import SwiftUI

struct ActivePilgrimageDashboard: View {
    @Environment(OngoingViewModel.self) private var viewModel
    let plan: PilgrimagePlan

    private var visitedCount: Int {
        plan.spots.filter { $0.isVisited }.count
    }

    private var totalCount: Int {
        plan.spots.count
    }

    private var nextUnvisitedSpot: PilgrimageSpot? {
        plan.spots.first { !$0.isVisited }
    }

    private var progressValue: Double {
        guard totalCount > 0 else { return 0 }
        return Double(visitedCount) / Double(totalCount)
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

                StatBox(
                    title: "Spots Progress",
                    count: "\(visitedCount)/\(totalCount)",
                    icon: "checkmark.location",
                    color: .green
                )

                ProgressView(value: progressValue)

                nextSpotView

                spotCheckInList

                Button {
                    viewModel.completePilgrimage(plan)
                } label: {
                    Label("End Pilgrimage", systemImage: "flag.checkered")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            }
            .padding()
        }
        .background(Color(.secondarySystemBackground))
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
                    }

                    Spacer()

                    Button {
                        viewModel.checkIn(spot)
                    } label: {
                        Image(systemName: spot.isVisited ? "checkmark.circle.fill" : "circle")
                    }
                    .disabled(spot.isVisited)
                }
                .padding()
                .background(Color(.systemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 16))
            }
        }
    }
}
