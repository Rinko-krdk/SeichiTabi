import SwiftUI

/// Compact connection between two consecutive places in an ordered guide.
/// It only offers a hand-off to a third-party map from place A to place B; it
/// never infers a route for an unordered list or requests route estimates.
struct PlaceConnectorRow: View {
    let from: SavedPlace
    let to: SavedPlace

    private var fromCoordinate: SpotCoordinate {
        SpotCoordinate(latitude: from.latitude, longitude: from.longitude)
    }

    private var toCoordinate: SpotCoordinate {
        SpotCoordinate(latitude: to.latitude, longitude: to.longitude)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(spacing: 0) {
                connectorLine
                Image(systemName: "figure.walk")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
                    .background(Color.secondary.opacity(0.12), in: Circle())
                    .accessibilityHidden(true)
                connectorLine
            }
            .frame(width: 28)

            VStack(alignment: .leading, spacing: 3) {
                Text("Walking")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("Directions to next place")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 4)

            MapDirectionsMenu(from: fromCoordinate, to: toCoordinate) {
                Label {
                    HStack(spacing: 5) {
                        Text("Maps")
                        Image(systemName: "chevron.down")
                            .font(.caption2.weight(.semibold))
                    }
                } icon: {
                    Image(systemName: "location.north.fill")
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.accentColor)
                .padding(.horizontal, 13)
                .padding(.vertical, 9)
                .background(Color.accentColor.opacity(0.12), in: Capsule())
            }
            .buttonStyle(.borderless)
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: 76)
        .padding(.horizontal, 12)
    }

    private var connectorLine: some View {
        Rectangle()
            .fill(Color.secondary.opacity(0.38))
            .frame(width: 1, height: 13)
    }
}
