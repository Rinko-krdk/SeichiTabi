import ImageIO
import Photos
import SwiftUI
import UIKit

struct ComparisonExportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var model: ComparePhotosModel
    let width: CGFloat

    @State private var file: ExportFile?
    @State private var rendering = false
    @State private var saving = false
    @State private var saved = false
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let file {
                        Image(uiImage: file.thumbnail)
                            .resizable()
                            .allowedDynamicRange(.high)
                            .scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: 260)
                            .accessibilityLabel("Export preview")
                    } else if let failure {
                        Text(failure)
                        Button("Retry") { Task { await render() } }
                            .disabled(rendering)
                    } else {
                        ProgressView("Preparing PNG…")
                            .frame(maxWidth: .infinity, minHeight: 160)
                    }
                    LabeledContent("Format", value: "PNG (Lossless)")
                    if let file {
                        LabeledContent("Resolution", value: file.resolution)
                        LabeledContent("Dynamic Range", value: file.isHDR ? "HDR" : "SDR")
                        LabeledContent("Bit Depth", value: "\(file.depth) bit")
                    }
                    Toggle("Include Information Footer", isOn: Binding(
                        get: { model.state.includesFooter },
                        set: { enabled in
                            file = nil
                            saved = false
                            failure = nil
                            model.state.includesFooter = enabled
                        }
                    ))
                    .disabled(rendering || saving)
                }
                if let file {
                    Section {
                        HStack {
                            Spacer(minLength: 0)
                            Button {
                                guard !saving else { return }
                                saving = true
                                Task { await save(file) }
                            } label: {
                                Image(systemName: "square.and.arrow.down")
                                    .font(.system(size: 22, weight: .semibold))
                            }
                            .buttonStyle(.borderedProminent)
                            .buttonBorderShape(.circle)
                            .disabled(saving || saved)
                            .accessibilityLabel("Save to Photos")
                            Spacer(minLength: 0)
                        }
                        .listRowSeparator(.hidden)

                        if let failure {
                            Text(failure)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .listRowSeparator(.hidden)
                        }
                    }
                    .controlSize(.large)
                    .listRowBackground(Color.clear)
                }
            }
            .navigationTitle("Export")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.disabled(saving)
                }
            }
            .interactiveDismissDisabled(saving)
            .task(id: model.state.includesFooter) { await render() }
        }
        .overlay {
            if saving {
                ZStack {
                    Color.black.opacity(0.2).ignoresSafeArea()
                    ProgressView()
                        .controlSize(.large)
                }
                .transition(.opacity)
            }
        }
        .disabled(saving)
    }

    private func render() async {
        guard !rendering, file == nil, let reference = model.reference,
              let photo = model.realPhoto else { return }
        rendering = true
        failure = nil
        defer { rendering = false }
        do {
            let state = model.state
            let layout = try await Task.detached {
                try ComparisonShareImage.Layout(reference: reference.data, photo: photo.data, crop: state.crop)
            }.value
            try Task.checkCancellation()
            var footer: CGImage?
            if state.includesFooter {
                let canvas = ComparisonCanvas(
                    reference: reference.preview, photo: photo.preview, width: width, state: state,
                    place: model.input.placeName, work: model.input.workName ?? model.resolvedWorkName,
                    capture: model.photoMetadata
                )
                let renderer = ImageRenderer(content: canvas.information)
                renderer.scale = CGFloat(layout.width) / width
                guard let image = renderer.cgImage else { throw ComparisonShareImage.Failure.memory }
                footer = image
            }
            let information = footer
            let generated = try await Task.detached(priority: .userInitiated) {
                let url = try ComparisonShareImage.write(reference: reference.data, photo: photo.data,
                                                         layout: layout, order: state.imageOrder, footer: information)
                return try ExportFile(url: url)
            }.value
            try Task.checkCancellation()
            file = generated
        } catch {
            failure = error.localizedDescription
        }
    }

    private func save(_ file: ExportFile) async {
        defer { saving = false }
        failure = nil
        var status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if status == .notDetermined {
            status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        }
        guard status == .authorized || status == .limited else {
            failure = String(localized: "Allow adding photos in Settings to save.")
            return
        }
        let url = file.url
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.forAsset().addResource(with: .photo, fileURL: url, options: nil)
            }
            saved = true
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            saving = false
            dismiss()
        } catch {
            failure = String(localized: "Couldn’t save to Photos. \(error.localizedDescription)")
        }
    }
}

// Keep the PNG alive through the Photos save transaction.
private nonisolated final class ExportFile: Sendable {
    let url: URL
    let thumbnail: UIImage
    let resolution: String
    let depth: Int
    let isHDR: Bool

    init(url: URL) throws {
        self.url = url
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
              let width = properties[kCGImagePropertyPixelWidth as String] as? Int,
              let height = properties[kCGImagePropertyPixelHeight as String] as? Int,
              let bits = properties[kCGImagePropertyDepth as String] as? Int else {
            try? FileManager.default.removeItem(at: url)
            throw ComparisonImageData.Failure.unreadable
        }
        resolution = "\(width) × \(height) px"
        depth = bits
        do {
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            isHDR = try ComparisonImageData.Source(data).hdrTransfer
            thumbnail = UIImage(cgImage: try ComparisonImageData.preview(from: data, maxPixels: 800))
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    deinit { try? FileManager.default.removeItem(at: url) }
}
