//
//  UnifiedSpotCard.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/08/03.
//

import SwiftUI

struct UnifiedSpotCard: View {
    @Environment(\.colorScheme) private var colorScheme

    let spot: PilgrimageSpot

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                
                spotThumbnail

                VStack(alignment: .leading, spacing: 6) {
                    Text(spot.name)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(2)

                    if let title = spot.sourceAnimeTitle, !title.isEmpty {
                        Text(title)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !spot.address.isEmpty {
                        Text(spot.address)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }

                Spacer()

                if spot.isFavorite {
                    Image(systemName: "star.fill")
                        .font(.subheadline)
                        .foregroundStyle(.yellow)
                }
            }

            if spot.photoData == nil, spot.imageURL != nil, let origin = spot.anitabiOrigin, !origin.isEmpty {
                if let value = spot.anitabiOriginURL, let url = URL(string: value), ["https", "http"].contains(url.scheme?.lowercased() ?? "") {
                    Link("Source: \(origin)", destination: url).font(.caption)
                } else { Text("Source: \(origin)").font(.caption) }
            }

            Divider()
                .opacity(0.5)

            VStack(alignment: .leading, spacing: 6) {
                Label(latitudeText, systemImage: "arrow.up")
                Label(longitudeText, systemImage: "arrow.right")
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                statusBadge(
                    title: spot.isVisited ? "Visited" : "Not visited",
                    icon: spot.isVisited ? "checkmark.circle.fill" : "circle",
                    color: spot.isVisited ? .green : .secondary
                )

                statusBadge(
                    title: spot.isFavorite ? "Favorite" : "Normal",
                    icon: spot.isFavorite ? "star.fill" : "star",
                    color: spot.isFavorite ? .yellow : .secondary
                )
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(colorScheme == .dark ? .secondarySystemGroupedBackground : .systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: Color.black.opacity(0.04), radius: 10, x: 0, y: 4)
    }

    private var latitudeText: String {
        String(format: "%.4f", spot.latitude)
    }

    private var longitudeText: String {
        String(format: "%.4f", spot.longitude)
    }

    private func statusBadge(title: String, icon: String, color: Color) -> some View {
        Label(title, systemImage: icon)
            .font(.caption)
            .fontWeight(.medium)
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(color.opacity(0.12))
            .clipShape(Capsule())
    }
    
    private var spotThumbnail: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.blue.opacity(0.12))
                .frame(width: 120, height: 80)

            
            if let data = spot.photoData, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else if let imageURLString = spot.imageURL,
               let url = URL(string: imageURLString) {

                AsyncImage(url: url) { phase in
                    switch phase {
                    case .empty:
                        ProgressView()

                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()

                    case .failure:
                        fallbackThumbnail

                    @unknown default:
                        fallbackThumbnail
                    }
                }
            } else {
                fallbackThumbnail
            }
        }
        .frame(width: 120, height: 80)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
    
    private var fallbackThumbnail: some View {
        Image(systemName: "photo")
            .font(.title2)
            .foregroundStyle(.secondary)
    }
}

