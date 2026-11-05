import SwiftUI
import AVFoundation

struct PilgrimageCameraView: View {
    let referencePhotoData: Data?
    let onConfirm: (Data) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var model: PilgrimageCameraViewModel<PilgrimageCameraService>
    @State private var restartID = UUID()
    @State private var showReferenceControls = false
    @State private var showCameraControls = false
    @State private var showZoomDial = false
    @State private var showsGrid = false
    private struct CameraTaskID: Equatable {
        let phase: ScenePhase
        let restartID: UUID
    }
    @GestureState private var drag = CGSize.zero
    @GestureState private var magnification: CGFloat = 1

    init(referencePhotoData: Data?, onConfirm: @escaping (Data) -> Void) {
        self.referencePhotoData = referencePhotoData
        self.onConfirm = onConfirm
        let defaults = UserDefaults.standard
        _model = State(initialValue: PilgrimageCameraViewModel(camera: PilgrimageCameraService(),
            defaultOpacity: defaults.object(forKey: AppPreferences.referenceOpacityKey) as? Double ?? 0.5,
            defaultShowsReference: defaults.object(forKey: AppPreferences.showsReferenceKey) as? Bool ?? true))
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                if let data = model.photoData, let image = UIImage(data: data) {
                    reviewScreen(image, data: data)
                } else if geometry.size.width > geometry.size.height {
                    HStack(spacing: 0) {
                        VStack(spacing: 0) {
                            topBar
                            previewArea
                            statusMessage
                        }
                        shutterBar(isLandscape: true)
                            .frame(width: 120)
                    }
                } else {
                    VStack(spacing: 0) {
                        topBar
                        previewArea
                        statusMessage
                        shutterBar(isLandscape: false)
                    }
                }
            }
            .background(.black)
            .foregroundStyle(.white)
            .preferredColorScheme(.dark)
            .toolbar(.hidden, for: .navigationBar)
            .overlay(alignment: .leading) {
                Color.clear.frame(width: 24).contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 20).onEnded { value in
                        guard value.startLocation.x <= 24, value.translation.width > 90,
                              abs(value.translation.height) < value.translation.width else { return }
                        if model.photoData != nil { model.photoData = nil; restartID = UUID() }
                        else { dismiss() }
                    })
                    .accessibilityHidden(true)
            }
        }
        .sheet(isPresented: $showReferenceControls) {
            NavigationStack {
                ScrollView { referenceControls.padding() }
                    .navigationTitle("Reference")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showReferenceControls = false } } }
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showCameraControls) {
            NavigationStack {
                ScrollView {
                    if let controls = model.controls {
                        CameraControlPanel(snapshot: controls) { change in Task { await model.adjustCamera(change) } }
                            .disabled(!model.isReady || model.isBusy || model.isAdjustingCamera || model.isZoomRequestPending)
                            .padding()
                    }
                    if let error = model.controlError {
                        Text(error).font(.footnote).foregroundStyle(.secondary).padding(.horizontal)
                    }
                }
                .navigationTitle("Camera Controls")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showCameraControls = false } } }
            }
            .presentationDetents([.medium, .large])
        }
        .task(id: CameraTaskID(phase: scenePhase, restartID: restartID)) {
            if scenePhase == .active && model.photoData == nil { await model.start() }
            else { model.stop() }
        }
        .onChange(of: scenePhase) { if scenePhase != .active { model.stop() } }
        .onDisappear { model.stop() }
    }

    private var topBar: some View {
        HStack(spacing: 4) {
            Button { dismiss() } label: {
                Image(systemName: "xmark").frame(width: 44, height: 44)
            }
            .accessibilityLabel("Cancel")
            Spacer(minLength: 0)
            if let controls = model.controls, controls.flashModes.count > 1 {
                Menu {
                    ForEach(controls.flashModes) { mode in
                        Button(mode.title) { Task { await model.adjustCamera(.flash(mode)) } }
                    }
                } label: {
                    Image(systemName: controls.flash == .off ? "bolt.slash" : (controls.flash == .auto ? "bolt.badge.a" : "bolt.fill"))
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Flash: \(controls.flash.title)")
                .disabled(!model.isReady || model.isBusy || model.isAdjustingCamera || model.isZoomRequestPending)
            }
            Menu {
                Button(showsGrid ? "Hide Grid" : "Show Grid", systemImage: "grid") { showsGrid.toggle() }
                Button("Camera Controls", systemImage: "slider.horizontal.3") { showCameraControls = true }
                    .disabled(model.controls == nil || model.isBusy)
            } label: {
                Image(systemName: "ellipsis.circle").frame(width: 44, height: 44)
            }
            .accessibilityLabel("More camera options")
        }
        .font(.system(size: 17, weight: .medium))
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
        .frame(maxWidth: 800)
        .frame(maxWidth: .infinity)
    }

    private var previewArea: some View {
        GeometryReader { geometry in
            let ratio: CGFloat = model.rotationAngle == 0 || model.rotationAngle == 180 ? 4.0 / 3 : 3.0 / 4
            let height = min(geometry.size.height, geometry.size.width / ratio)
            ZStack(alignment: .bottom) {
                viewfinder
                    .frame(width: max(1, height * ratio), height: max(1, height))
                    .clipped()
                    .overlay { if showsGrid { cameraGrid.allowsHitTesting(false).accessibilityHidden(true) } }
                if let controls = model.controls, controls.zoomRange.lowerBound < controls.zoomRange.upperBound {
                    VStack(spacing: 4) {
                        if showZoomDial {
                            CameraZoomDial(value: controls.zoom, range: controls.zoomRange) { value in
                                model.requestZoom(value, animated: false)
                            }
                            .id(model.controlError ?? "")
                            .frame(width: min(300, geometry.size.width - 32), height: 145)
                            .background(.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 18))
                            .overlay(alignment: .topTrailing) {
                                Button { showZoomDial = false } label: {
                                    Image(systemName: "xmark").frame(width: 44, height: 44)
                                }.accessibilityLabel("Close zoom dial")
                            }
                        }
                        HStack(spacing: 0) {
                            ForEach(CameraZoomPresets.values(in: controls.zoomRange), id: \.self) { factor in
                                Button {
                                    model.requestZoom(factor, animated: true)
                                } label: {
                                    Text("\(factor.formatted(.number.precision(.fractionLength(0...1))))×")
                                        .font(.subheadline.weight(.semibold)).monospacedDigit()
                                        .foregroundStyle(abs(controls.zoom - factor) < 0.05 ? .yellow : .white)
                                        .frame(minWidth: 48, minHeight: 44)
                                        .contentShape(Rectangle())
                                }
                                .accessibilityLabel("Zoom \(factor.formatted(.number.precision(.fractionLength(0...1)))) times")
                                .accessibilityHint("Long press to open the zoom dial")
                                .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in showZoomDial = true })
                            }
                        }
                        .buttonStyle(.plain)
                        .background(.black.opacity(0.7), in: Capsule())
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                    .disabled(!model.isReady || model.isBusy || model.isAdjustingCamera)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var cameraGrid: some View {
        GeometryReader { geometry in
            Path { path in
                for fraction in [1.0 / 3, 2.0 / 3] {
                    let x = geometry.size.width * fraction, y = geometry.size.height * fraction
                    path.move(to: CGPoint(x: x, y: 0)); path.addLine(to: CGPoint(x: x, y: geometry.size.height))
                    path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: geometry.size.width, y: y))
                }
            }.stroke(.white.opacity(0.55), lineWidth: 0.5)
        }
    }

    @ViewBuilder private var statusMessage: some View {
        if let error = model.errorMessage {
            VStack(spacing: 4) {
                Text(error).font(.footnote).multilineTextAlignment(.center)
                if model.permissionDenied {
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                } else {
                    Button("Retry Camera") { restartID = UUID() }.disabled(model.isBusy)
                }
            }.padding(8)
        } else if let error = model.controlError {
            Text(error).font(.footnote).multilineTextAlignment(.center).padding(8)
        } else if !model.isReady {
            ProgressView("Starting camera…").tint(.white).padding(8)
        }
    }

    private func shutterBar(isLandscape: Bool) -> some View {
        let content = HStack(spacing: 0) {
            referenceButton
            Spacer(minLength: 0)
            Button { Task { await model.capture() } } label: {
                ZStack {
                    Circle().strokeBorder(.white, lineWidth: 4).frame(width: 76, height: 76)
                    Circle().fill(.white).frame(width: 62, height: 62)
                    if model.isBusy { ProgressView().tint(.black) }
                }.frame(width: 88, height: 88).contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.isBusy ? "Capturing photo" : "Take Photo")
            .disabled(!model.isReady || model.isBusy || model.isAdjustingCamera || model.isZoomRequestPending)
            .opacity(!model.isReady || model.isBusy || model.isAdjustingCamera || model.isZoomRequestPending ? 0.5 : 1)
            Spacer(minLength: 0)
            if referencePhotoData != nil {
                Button { model.showsReference.toggle() } label: {
                    Image(systemName: model.showsReference ? "eye" : "eye.slash")
                        .font(.title3).frame(width: 56, height: 56)
                }.accessibilityLabel(model.showsReference ? "Hide reference" : "Show reference")
            } else {
                Color.clear.frame(width: 56, height: 56).accessibilityHidden(true)
            }
        }.buttonStyle(.plain)
        return Group {
            if isLandscape {
                VStack(spacing: 12) {
                    referenceButton
                    Button { Task { await model.capture() } } label: {
                        ZStack {
                            Circle().strokeBorder(.white, lineWidth: 4).frame(width: 70, height: 70)
                            Circle().fill(.white).frame(width: 56, height: 56)
                            if model.isBusy { ProgressView().tint(.black) }
                        }.frame(width: 80, height: 80)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(model.isBusy ? "Capturing photo" : "Take Photo")
                    .disabled(!model.isReady || model.isBusy || model.isAdjustingCamera || model.isZoomRequestPending)
                    .opacity(!model.isReady || model.isBusy || model.isAdjustingCamera || model.isZoomRequestPending ? 0.5 : 1)
                    if referencePhotoData != nil {
                        Button { model.showsReference.toggle() } label: {
                            Image(systemName: model.showsReference ? "eye" : "eye.slash").frame(width: 44, height: 44)
                        }.accessibilityLabel(model.showsReference ? "Hide reference" : "Show reference")
                    }
                }.frame(maxHeight: .infinity)
            } else {
                content.frame(maxWidth: 400).padding(.horizontal, 24).padding(.vertical, 12)
            }
        }
    }

    @ViewBuilder private var referenceButton: some View {
        if let data = referencePhotoData, let image = UIImage(data: data) {
            Button { showReferenceControls = true } label: {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(width: 46, height: 46).clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.35)))
                    .frame(width: 56, height: 56)
            }.accessibilityLabel("Reference image settings")
        } else {
            Color.clear.frame(width: 56, height: 56).accessibilityHidden(true)
        }
    }

    private func reviewScreen(_ image: UIImage, data: Data) -> some View {
        VStack(spacing: 16) {
            HStack {
                Button("Cancel") { dismiss() }.frame(minHeight: 44)
                Spacer()
                Text("Review Photo").font(.headline)
                Spacer()
                Color.clear.frame(width: 50, height: 44).accessibilityHidden(true)
            }.padding(.horizontal)
            Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityLabel("Captured photo, without reference overlay")
            HStack(spacing: 24) {
                Button("Retake") { model.photoData = nil; restartID = UUID() }.buttonStyle(.bordered)
                Button("Use Photo") { onConfirm(data); dismiss() }.buttonStyle(.borderedProminent)
            }.controlSize(.large).padding(.bottom, 16)
        }
    }

    private var viewfinder: some View {
        ZStack {
            CameraPreview(session: model.camera.session, allowsFocus: model.isReady && !model.isBusy && !model.isAdjustingCamera && !model.isZoomRequestPending && model.controls?.supportsPointFocus == true && model.controls?.manualFocus == false,
                          onRotation: { model.rotationAngle = $0 }, onFocus: { point in
                Task { await model.adjustCamera(.focus(x: point.x, y: point.y)) }
            })
            if model.showsReference, let data = referencePhotoData, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFit()
                    .scaleEffect(min(4, max(0.25, model.scale * magnification)))
                    .offset(x: model.offset.width + drag.width, y: model.offset.height + drag.height)
                    .opacity(model.opacity)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            }
        }
        .gesture(DragGesture().updating($drag) { value, state, _ in state = value.translation }
            .onEnded { model.moveReference(by: $0.translation) },
            including: model.showsReference && referencePhotoData != nil ? .all : .subviews)
        .simultaneousGesture(MagnifyGesture().updating($magnification) { value, state, _ in state = value.magnification }
            .onEnded { model.scaleReference(by: $0.magnification) },
            including: model.showsReference && referencePhotoData != nil ? .all : .subviews)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Camera viewfinder. Camera and reference controls are available below.")
    }

    private var referenceControls: some View {
        @Bindable var model = model
        return VStack(spacing: 12) {
            Toggle("Show Reference", isOn: $model.showsReference)
            Group {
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
            .disabled(!model.showsReference)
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
    let allowsFocus: Bool
    let onRotation: (CGFloat) -> Void
    let onFocus: (CGPoint) -> Void
    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspect
        view.onRotation = onRotation
        view.onFocus = onFocus
        view.allowsFocus = allowsFocus
        view.addGestureRecognizer(UITapGestureRecognizer(target: view, action: #selector(PreviewView.focus(_:))))
        return view
    }
    func updateUIView(_ view: PreviewView, context: Context) {
        view.onRotation = onRotation
        view.onFocus = onFocus
        view.allowsFocus = allowsFocus
        view.setNeedsLayout()
    }

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        var onRotation: ((CGFloat) -> Void)?
        var onFocus: ((CGPoint) -> Void)?
        var allowsFocus = false
        private let focusIndicator = CAShapeLayer()
        private var lastAngle: CGFloat?

        @objc func focus(_ recognizer: UITapGestureRecognizer) {
            guard allowsFocus else { return }
            let point = recognizer.location(in: self)
            let imageRect = previewLayer.layerRectConverted(fromMetadataOutputRect: CGRect(x: 0, y: 0, width: 1, height: 1))
            guard imageRect.contains(point) else { return }
            let devicePoint = previewLayer.captureDevicePointConverted(fromLayerPoint: point)
            guard devicePoint.x.isFinite, devicePoint.y.isFinite,
                  (0...1).contains(devicePoint.x), (0...1).contains(devicePoint.y) else { return }
            onFocus?(devicePoint)
            focusIndicator.removeAllAnimations()
            focusIndicator.path = UIBezierPath(roundedRect: CGRect(x: point.x - 25, y: point.y - 25, width: 50, height: 50), cornerRadius: 4).cgPath
            focusIndicator.strokeColor = UIColor.systemYellow.cgColor
            focusIndicator.fillColor = UIColor.clear.cgColor
            focusIndicator.lineWidth = 2
            focusIndicator.opacity = 0
            if focusIndicator.superlayer == nil { layer.addSublayer(focusIndicator) }
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1
            fade.toValue = 0
            fade.duration = 1
            focusIndicator.add(fade, forKey: "focus")
        }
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
