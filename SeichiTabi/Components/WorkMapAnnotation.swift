import CoreGraphics
import SwiftUI

/// Map annotation that mirrors the Atlas map marker but loads the work cover
/// lazily for a single place. It reuses the shared `AtlasWorkCovers` memory and
/// disk cache, so re-rendering the map does not trigger new downloads.
struct WorkMapAnnotation: View {
    let workID: Int?
    let title: String
    var isVisited = false

    @State private var image: CGImage?

    private let side: CGFloat = 32

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "film")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color(uiColor: .systemBackground))
            }
        }
        .frame(width: side, height: side)
        .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 7))
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.white, lineWidth: 1.5))
        .overlay(alignment: .bottomTrailing) {
            if isVisited { visitedBadge.offset(x: 4, y: 4) }
        }
        .shadow(color: .black.opacity(0.25), radius: 3, y: 2)
        .frame(width: 44, height: 44)
        .accessibilityLabel(isVisited ? "\(title), visited" : title)
        .task(id: workID) { await loadCover() }
    }

    private var visitedBadge: some View {
        ZStack {
            Circle().fill(.green)
            Image(systemName: "checkmark")
                .font(.system(size: 7, weight: .bold))
                .foregroundStyle(.white)
        }
        .frame(width: 14, height: 14)
        .overlay(Circle().strokeBorder(.white, lineWidth: 1.5))
    }

    private func loadCover() async {
        guard let workID, workID > 0, let covers = AtlasWorkCovers.shared else { return }
        image = await covers.cover(for: workID)
    }
}
