import PhotosUI
import SwiftUI

struct ComparePhotosView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model: ComparePhotosModel
    @State private var pickerItem: PhotosPickerItem?
    @State private var isPickingImage = false
    @State private var pickingReference = false
    @State private var showsExport = false
    @State private var isCropping = false
    @State private var previewWidth: CGFloat = 0

    init(input: ComparePhotosInput) {
        _model = State(initialValue: ComparePhotosModel(input: input))
    }

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let reference = model.reference, let photo = model.realPhoto, previewWidth > 0 {
                        if isCropping {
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
                            .pickerStyle(.segmented)
                            Button("Reset", systemImage: "arrow.counterclockwise") {
                                model.state.crop.reset()
                            }
                        }
                        Button(isCropping ? "Done Cropping" : "Crop", systemImage: "crop") {
                            isCropping.toggle()
                        }
                        canvas(reference: reference.preview, photo: photo.preview, width: previewWidth,
                               cropEditor: isCropping ? $model.state.crop : nil)
                    } else {
                        slot(model.reference?.preview, status: model.referenceStatus, title: "Reference")
                        slot(model.realPhoto?.preview, status: model.realPhotoStatus, title: "My Photo")
                    }

                    if let credit = model.referenceCredit {
                        Text(credit).font(.footnote).foregroundStyle(.secondary)
                    }
                    if model.canCompare {
                        if case .failed(let message) = model.referenceStatus {
                            Text(message).font(.footnote).foregroundStyle(.secondary)
                        }
                        if case .failed(let message) = model.realPhotoStatus {
                            Text(message).font(.footnote).foregroundStyle(.secondary)
                        }
                    }

                    ViewThatFits(in: .horizontal) {
                        HStack { pickerButtons }
                        VStack(alignment: .leading) { pickerButtons }
                    }
                    .buttonStyle(.bordered)

                    Button("Swap Images", systemImage: "arrow.up.arrow.down") {
                        model.swapOrder()
                    }
                    .disabled(!model.canCompare)
                    .sensoryFeedback(.selection, trigger: model.state.imageOrder)

                    Toggle("Include Information Footer", isOn: $model.state.includesFooter)

                    if let reason = model.exportBlockReason {
                        Text(reason)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { previewWidth = $0 }
                .padding(16)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .background(Color(.systemGroupedBackground))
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
    }

    @ViewBuilder
    private var pickerButtons: some View {
        Button("Reference", systemImage: "film") { pick(reference: true) }
        Button("My Photo", systemImage: "photo") { pick(reference: false) }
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
                Label(title, systemImage: "photo")
            }
            if case .failed(let message) = status {
                Text(message).font(.footnote).foregroundStyle(.secondary)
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
