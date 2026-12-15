import PhotosUI
import SwiftUI

struct ComparePhotosView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var model: ComparePhotosModel
    @State private var pickerItem: PhotosPickerItem?
    @State private var isPickingImage = false
    @State private var pickingReference = false
    @State private var showsExport = false
    @State private var isCropping = false
    @State private var viewport: CGSize = .zero

    private var previewWidth: CGFloat { max(0, min(viewport.width, 640) - 32) }

    init(input: ComparePhotosInput) {
        _model = State(initialValue: ComparePhotosModel(input: input))
    }

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 12) {
                        if let reference = model.reference, let photo = model.realPhoto, previewWidth > 0 {
                            canvas(reference: reference.preview, photo: photo.preview, width: previewWidth,
                                   cropEditor: isCropping ? $model.state.crop : nil)
                        } else {
                            slot(model.reference?.preview, status: model.referenceStatus, title: "Reference")
                            slot(model.realPhoto?.preview, status: model.realPhotoStatus, title: "My Photo")
                        }
                        if let credit = model.referenceCredit {
                            Text(credit).font(.footnote).foregroundStyle(.secondary)
                        }
                        statusMessage
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, canvasInset)
                    .padding(16)
                    .frame(maxWidth: 640)
                    .frame(maxWidth: .infinity)
                }
                .onGeometryChange(for: CGSize.self) { $0.size } action: { viewport = $0 }
                .scrollBounceBehavior(.basedOnSize)

                Divider()
                editingTools
                    .frame(maxWidth: 640)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
            }
            .background(Color(white: 0.065).ignoresSafeArea())
            .navigationTitle("Compare Photos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Export") { showsExport = true }
                        .disabled(model.exportBlockReason != nil || showsExport)
                }
            }
            .photosPicker(isPresented: $isPickingImage, selection: $pickerItem, matching: .images,
                          preferredItemEncoding: .current)
            .onChange(of: pickerItem) { _, item in
                guard let item else { return }
                pickerItem = nil
                if pickingReference {
                    Task { await model.replaceReference(with: item) }
                } else {
                    Task { await model.replacePhoto(with: item) }
                }
            }
            .sheet(isPresented: $showsExport) {
                ComparisonExportSheet(model: model, width: previewWidth > 0 ? previewWidth : 360)
            }
            .task { await model.prepare() }
        }
        .preferredColorScheme(.dark)
    }

    // Anchor to the initial Match composition, independent of footer, crop edits and tool selection.
    private var canvasInset: CGFloat {
        guard let image = model.reference?.preview, model.canCompare else { return 0 }
        let pairedHeight = 2 * previewWidth * image.size.height / image.size.width
        return max(0, (viewport.height - pairedHeight - 96) / 2)
    }

    private var statusMessage: some View {
        VStack(spacing: 4) {
            if case .failed(let message) = model.referenceStatus {
                Text(message)
            }
            if case .failed(let message) = model.realPhotoStatus {
                Text(message)
            }
            if let reason = model.exportBlockReason, model.canCompare {
                if model.referenceStatus == .loading || model.realPhotoStatus == .loading {
                    ProgressView(reason)
                } else {
                    Text(reason)
                }
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
    }

    // Both tool sets participate in layout so changing tools never resizes the viewport.
    private var editingTools: some View {
        @Bindable var model = model
        return ZStack {
            HStack(spacing: 0) {
                tool("Reference", symbol: "film") { pick(reference: true) }
                tool("My Photo", symbol: "photo") { pick(reference: false) }
                tool("Crop", symbol: "crop") { isCropping = true }
                    .disabled(!model.canCompare)
                tool("Swap", symbol: "arrow.up.arrow.down") { model.swapOrder() }
                    .disabled(!model.canCompare)
                    .sensoryFeedback(.selection, trigger: model.state.imageOrder)
                tool("Footer", symbol: model.state.includesFooter ? "info.circle.fill" : "info.circle") {
                    model.state.includesFooter.toggle()
                }
                .foregroundStyle(model.state.includesFooter ? Color.accentColor : Color.primary)
                .accessibilityLabel("Include Information Footer")
                .accessibilityAddTraits(model.state.includesFooter ? .isSelected : [])
            }
            .opacity(isCropping ? 0 : 1)
            .allowsHitTesting(!isCropping)
            .accessibilityHidden(isCropping)

            if let reference = model.reference, let photo = model.realPhoto {
                HStack(spacing: 8) {
                    Button {
                        model.state.crop.reset()
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Reset crop")

                    Picker("Crop ratio", selection: Binding(
                        get: { model.state.crop.mode },
                        set: { mode in
                            model.state.crop.mode = mode
                            let geometry = model.state.crop.geometry(
                                photoRatio: photo.preview.size.height / photo.preview.size.width,
                                referenceRatio: reference.preview.size.height / reference.preview.size.width
                            )
                            model.state.crop.offset = geometry.offset
                        }
                    )) {
                        ForEach(ComparisonCrop.Mode.allCases, id: \.self) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .pickerStyle(.segmented)

                    Button("Done Cropping", systemImage: "checkmark") { isCropping = false }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderedProminent)
                        .buttonBorderShape(.circle)
                        .controlSize(.large)
                }
                .opacity(isCropping ? 1 : 0)
                .allowsHitTesting(isCropping)
                .accessibilityHidden(!isCropping)
            }
        }
    }

    private func tool(_ title: LocalizedStringKey, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: symbol).font(.title3).accessibilityHidden(true)
                if !typeSize.isAccessibilitySize {
                    Text(title).font(.caption2).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private func pick(reference: Bool) {
        pickingReference = reference
        isPickingImage = true
    }

    private func slot(_ image: UIImage?, status: ComparePhotosModel.LoadStatus, title: LocalizedStringKey) -> some View {
        VStack(spacing: 8) {
            if let image {
                Image(uiImage: image).resizable().allowedDynamicRange(.high).scaledToFit()
            } else if status == .loading {
                ProgressView(title)
            } else {
                Text(title).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 96)
        .background(Color(.secondarySystemGroupedBackground))
    }

    private func canvas(reference: UIImage, photo: UIImage, width: CGFloat,
                        cropEditor: Binding<ComparisonCrop>? = nil) -> ComparisonCanvas {
        ComparisonCanvas(reference: reference, photo: photo, width: width, state: model.state,
                         place: model.input.placeName, work: model.input.workName ?? model.resolvedWorkName,
                         capture: model.photoMetadata, cropEditor: cropEditor)
    }
}
