import SwiftUI
import AVFoundation

struct PilgrimageCameraView: View {
    let referencePhotoData: Data?
    let onConfirm: (Data) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var model = PilgrimageCameraViewModel(camera: PilgrimageCameraService())
    @State private var restartID = UUID()
    private struct CameraTaskID: Equatable {
        let phase: ScenePhase
        let restartID: UUID
    }
    @GestureState private var drag = CGSize.zero
    @GestureState private var magnification: CGFloat = 1

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            GeometryReader { geometry in
                ScrollView {
                    VStack(spacing: 20) {
                        if let data = model.photoData, let image = UIImage(data: data) {
                            Image(uiImage: image).resizable().scaledToFit()
                                .frame(maxHeight: max(220, geometry.size.height - 160))
                                .accessibilityLabel("Captured photo, without reference overlay")
                            HStack {
                                Button("Retake", systemImage: "arrow.counterclockwise") {
                                    model.photoData = nil
                                    restartID = UUID()
                                }.buttonStyle(.bordered)
                                Button("Use Photo", systemImage: "checkmark") { onConfirm(data); dismiss() }
                                    .buttonStyle(.borderedProminent)
                            }
                        } else {
                            viewfinder
                                .frame(width: finderSize(in: geometry.size).width, height: finderSize(in: geometry.size).height)
                                .clipped()
                                .background(.black)
                            if referencePhotoData != nil { referenceControls }
                            if let error = model.errorMessage {
                                Text(error).font(.callout).multilineTextAlignment(.center)
                                if model.permissionDenied {
                                    Button("Open Settings") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
                                } else {
                                    Button("Retry Camera") { restartID = UUID() }.disabled(model.isBusy)
                                }
                            }
                            Button { Task { await model.capture() } } label: {
                                Label(model.isBusy ? "Capturing…" : "Take Photo", systemImage: "camera.fill")
                                    .frame(minWidth: 160, minHeight: 44)
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(!model.isReady || model.isBusy)
                            if !model.isReady && model.errorMessage == nil { ProgressView("Starting camera…") }
                        }
                    }
                    .padding()
                    .frame(maxWidth: .infinity)
                }
            }
            .background(Color(.systemBackground))
            .navigationTitle(model.photoData == nil ? "Match the Scene" : "Review Photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .task(id: CameraTaskID(phase: scenePhase, restartID: restartID)) {
            if scenePhase == .active && model.photoData == nil { await model.start() }
            else { model.stop() }
        }
        .onChange(of: scenePhase) { if scenePhase != .active { model.stop() } }
        .onDisappear { model.stop() }
    }

    private func finderSize(in size: CGSize) -> CGSize {
        let ratio: CGFloat = model.rotationAngle == 0 || model.rotationAngle == 180 ? 4.0 / 3 : 3.0 / 4
        let height = min(max(160, size.height * 0.58), (size.width - 32) / ratio)
        return CGSize(width: height * ratio, height: height)
    }

    private var viewfinder: some View {
        ZStack {
            CameraPreview(session: model.camera.session) { model.rotationAngle = $0 }
            if model.showsReference, let data = referencePhotoData, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFit()
                    .scaleEffect(min(4, max(0.25, model.scale * magnification)))
                    .offset(x: model.offset.width + drag.width, y: model.offset.height + drag.height)
                    .opacity(model.opacity)
                    .accessibilityHidden(true)
            }
            Color.clear.contentShape(Rectangle())
                .gesture(DragGesture().updating($drag) { value, state, _ in state = value.translation }
                    .onEnded { model.offset.width += $0.translation.width; model.offset.height += $0.translation.height })
                .simultaneousGesture(MagnifyGesture().updating($magnification) { value, state, _ in state = value.magnification }
                    .onEnded { model.scale = min(4, max(0.25, model.scale * $0.magnification)) })
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Camera viewfinder. Reference alignment is adjustable below.")
    }

    private var referenceControls: some View {
        @Bindable var model = model
        return VStack(spacing: 12) {
            Toggle("Show Reference", isOn: $model.showsReference)
            HStack {
                Text("Opacity")
                Slider(value: $model.opacity, in: 0...1).accessibilityLabel("Reference opacity")
            }
            HStack {
                Text("Scale")
                Slider(value: $model.scale, in: 0.25...4).accessibilityLabel("Reference scale")
            }
            HStack {
                alignmentButton("Move reference left", symbol: "arrow.left") { model.offset.width -= 16 }
                alignmentButton("Move reference right", symbol: "arrow.right") { model.offset.width += 16 }
                alignmentButton("Move reference up", symbol: "arrow.up") { model.offset.height -= 16 }
                alignmentButton("Move reference down", symbol: "arrow.down") { model.offset.height += 16 }
                Button("Reset") { model.resetReference() }.frame(minHeight: 44)
            }
        }
        .frame(maxWidth: 540)
        .disabled(model.isBusy)
    }

    private func alignmentButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(minWidth: 44, minHeight: 44) }
            .accessibilityLabel(title)
    }
}

private struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    let onRotation: (CGFloat) -> Void
    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspect
        view.onRotation = onRotation
        return view
    }
    func updateUIView(_ view: PreviewView, context: Context) { view.setNeedsLayout() }

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        var onRotation: ((CGFloat) -> Void)?
        private var lastAngle: CGFloat?
        override func layoutSubviews() {
            super.layoutSubviews()
            guard let orientation = window?.windowScene?.effectiveGeometry.interfaceOrientation else { return }
            let angle: CGFloat
            switch orientation {
            case .landscapeRight: angle = 0
            case .landscapeLeft: angle = 180
            case .portraitUpsideDown: angle = 270
            default: angle = 90
            }
            if let connection = previewLayer.connection, connection.isVideoRotationAngleSupported(angle) {
                connection.videoRotationAngle = angle
            }
            if lastAngle != angle {
                lastAngle = angle
                DispatchQueue.main.async { [weak self] in self?.onRotation?(angle) }
            }
        }
    }
}
