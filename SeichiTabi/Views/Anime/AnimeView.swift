import SwiftUI

struct AnimeView: View {
    let model: AtlasViewModel
    let showWorkOnMap: (AtlasWork) -> Void

    var body: some View {
        AtlasBrowseView(
            model: model,
            title: "Anime",
            showsDoneButton: false,
            showWorkOnMap: showWorkOnMap
        )
    }
}
