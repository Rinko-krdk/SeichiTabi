import SwiftUI

struct AppleMapsImportSection: View {
    let state: AppleMapsImportState
    let onPlaceImported: (AppleMapsPlace) -> Void

    @Environment(\.openURL) private var openURL

    var body: some View {
        Section {
            Button("Open Apple Maps", systemImage: "arrow.up.right.square") {
                openURL(URL(string: "maps://")!) { accepted in
                    if !accepted { state.error = "Apple Maps isn't available on this device." }
                }
            }
            TextField("Paste Apple Maps location link", text: Binding(
                get: { state.link },
                set: state.updateLink
            ), axis: .vertical)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()

            Button("Import Location") { state.importLocation(onPlaceImported) }
                .disabled(!state.canImport)
            if state.isImporting { ProgressView("Reading location…") }
            if let error = state.error { Text(error).font(.footnote).foregroundStyle(.secondary) }
        } header: {
            Text("From Apple Maps")
        } footer: {
            Text("In Apple Maps, select a place or drop a pin, choose Share and Copy Link, then paste it here. Review the imported fields.")
        }
    }
}

@Observable
final class AppleMapsImportState {
    private(set) var link = ""
    var error: String?
    private var importTask: Task<Void, Never>?

    var isImporting: Bool { importTask != nil }
    var canImport: Bool { !isImporting && !trimmedLink.isEmpty }

    private var trimmedLink: String {
        link.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func updateLink(_ updatedLink: String) {
        guard updatedLink != link else { return }
        cancelImport()
        error = nil
        link = updatedLink
    }

    func importLocation(_ onPlaceImported: @escaping (AppleMapsPlace) -> Void) {
        guard canImport else { return }
        let submittedLink = trimmedLink
        error = nil
        importTask = Task { @MainActor [weak self] in
            do {
                let place = try await AppleMapsLinkService().resolve(submittedLink)
                guard !Task.isCancelled else { return }
                onPlaceImported(place)
            } catch {
                guard !Task.isCancelled else { return }
                self?.error = error.localizedDescription
            }
            self?.importTask = nil
        }
    }

    func cancelImport() {
        importTask?.cancel()
        importTask = nil
    }
}
