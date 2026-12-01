import SwiftUI
import PhotosUI

struct SpotPhotoPicker: View {
    @Binding var photoData: Data?
    @Binding var isLoading: Bool
    var title = "Photo"
    @State private var selectedItem: PhotosPickerItem?
    @State private var errorMessage: String?
    @State private var loadID = UUID()

    var body: some View {
        Section(title) {
            if let photoData, let image = UIImage(data: photoData) {
                Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 220)
                    .accessibilityLabel("Selected \(title.lowercased())")
            }
            PhotosPicker(selection: Binding(get: { selectedItem }, set: { item in
                guard selectedItem != item else { return }
                loadID = UUID()
                isLoading = item != nil
                selectedItem = item
            }), matching: .images) {
                Label(photoData == nil ? "Choose Photo" : "Replace Photo", systemImage: "photo.on.rectangle")
            }
            if isLoading { ProgressView("Loading photo…") }
            if photoData != nil {
                Button("Remove Selected Photo", role: .destructive) {
                    loadID = UUID(); selectedItem = nil; photoData = nil; isLoading = false; errorMessage = nil
                }
            }
            if let errorMessage { Text(errorMessage).font(.footnote).foregroundStyle(.secondary) }
        }
        .task(id: selectedItem) { [selectedItem] in
            guard !Task.isCancelled else { return }
            let token = UUID(); loadID = token
            guard let selectedItem else { isLoading = false; return }
            isLoading = true; errorMessage = nil
            defer { if loadID == token { isLoading = false } }
            do {
                guard let data = try await selectedItem.loadTransferable(type: Data.self) else { throw SpotPhotoEncoding.Failure.unreadable }
                let prepared = try await Task.detached(priority: .userInitiated) { try SpotPhotoEncoding.jpeg(from: data) }.value
                guard loadID == token, !Task.isCancelled else { return }
                photoData = prepared
            } catch {
                guard loadID == token, !Task.isCancelled else { return }
                errorMessage = error.localizedDescription
                // Let the user select the same asset to retry after an iCloud/network failure.
                self.selectedItem = nil
            }
        }
        .onDisappear { loadID = UUID(); isLoading = false }
    }
}
