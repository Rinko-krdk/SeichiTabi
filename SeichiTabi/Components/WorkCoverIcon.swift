import CoreGraphics
import SwiftUI

/// Localized work-cover thumbnail reused by Atlas browse and the home work
/// search. It uses the existing `AtlasLocalMedia` icons and shared
/// `AtlasWorkCovers` cache and never downloads on its own.
struct WorkCoverIcon: View {
    let workID: Int
    let media: AtlasLocalMedia
    let covers: AtlasWorkCovers?
    var size = CGSize(width: 44, height: 60)
    var cornerRadius: CGFloat = 6

    @State private var image: CGImage?

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "film")
                    .font(.system(size: min(size.width, size.height) * 0.45))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size.width, height: size.height)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .task(id: workID) {
            if let local = await media.icons(for: [workID])[workID] {
                image = local.image
                return
            }
            image = await covers?.cover(for: workID)
        }
    }
}
