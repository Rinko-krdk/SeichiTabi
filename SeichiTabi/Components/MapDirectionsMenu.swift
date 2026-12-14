import SwiftUI

/// Native menu offering Apple Maps and Google Maps. A nil `from` means the
/// user's current location; a value navigates from that coordinate instead.
struct MapDirectionsMenu<Content: View>: View {
    let from: SpotCoordinate?
    let to: SpotCoordinate
    private let content: Content

    @Environment(\.openURL) private var openURL
    @State private var errorMessage: String?

    init(from: SpotCoordinate?, to: SpotCoordinate, @ViewBuilder content: () -> Content) {
        self.from = from
        self.to = to
        self.content = content()
    }

    var body: some View {
        Menu {
            Button {
                openAppleMaps()
            } label: {
                Label("Apple Maps", systemImage: "map")
            }
            Button {
                openGoogleMaps()
            } label: {
                Label("Google Maps", systemImage: "globe")
            }
        } label: {
            content
        }
        .disabled(!to.isValid || (from.map { !$0.isValid } ?? false))
        .operationError("Couldn't Open Maps", message: $errorMessage)
    }

    private func openAppleMaps() {
        guard let url = MapDirections.appleMapsURL(from: from, to: to) else {
            errorMessage = "This place does not have valid coordinates."
            return
        }
        openURL(url) { accepted in
            if !accepted { errorMessage = "Apple Maps could not be opened." }
        }
    }

    private func openGoogleMaps() {
        guard let deepLink = MapDirections.googleMapsDeepLink(from: from, to: to),
              let webURL = MapDirections.googleMapsWebURL(from: from, to: to) else {
            errorMessage = "This place does not have valid coordinates."
            return
        }
        openURL(deepLink) { accepted in
            guard !accepted else { return }
            openURL(webURL) { webAccepted in
                if !webAccepted { errorMessage = "Google Maps could not be opened." }
            }
        }
    }
}
