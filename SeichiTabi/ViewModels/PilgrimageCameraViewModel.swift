import SwiftUI

nonisolated enum PilgrimageCameraError: LocalizedError {
    case denied, unavailable, interrupted, captureFailed
    var errorDescription: String? {
        switch self {
        case .denied: return "Camera access is off. Enable it in Settings, or choose a photo from your library."
        case .unavailable: return "The back camera isn't available. You can still choose a photo or save a text record."
        case .interrupted: return "The camera was interrupted. Return to the app and try again."
        case .captureFailed: return "The photo couldn't be captured. Please try again."
        }
    }
}

// A narrow camera boundary allows lifecycle and late-result checks without camera hardware.
@MainActor
protocol PilgrimageCameraCapturing: AnyObject {
    var onInterruption: (@MainActor @Sendable () -> Void)? { get set }
    var onZoomChanged: (@MainActor @Sendable (Double) -> Void)? { get set }
    func requestAccess() async throws
    func start() async throws
    func stop()
    func capture(rotationAngle: CGFloat) async throws -> Data
    func controlSnapshot() async throws -> CameraControlSnapshot
    func apply(_ change: CameraControlChange) async throws -> CameraControlSnapshot
    func setZoom(_ value: Double, animated: Bool) async throws
}

@MainActor
@Observable
final class PilgrimageCameraViewModel<Camera: PilgrimageCameraCapturing> {
    let camera: Camera
    var photoData: Data?
    var errorMessage: String?
    var permissionDenied = false
    var isReady = false
    var isBusy = false
    var opacity = 0.5
    var showsReference = true
    var scale: CGFloat = 1
    var offset = CGSize.zero
    var rotationAngle: CGFloat = 90
    var controls: CameraControlSnapshot?
    var controlError: String?
    var isAdjustingCamera = false
    var isZoomRequestPending = false
    private var pendingZoom: (value: Double, animated: Bool)?
    private var zoomWorkerID = UUID()
    private var adjustmentID = UUID()
    private var generation = UUID()
    private let defaultOpacity: Double
    private let defaultShowsReference: Bool

    init(camera: Camera, defaultOpacity: Double = 0.5, defaultShowsReference: Bool = true) {
        self.camera = camera
        self.defaultOpacity = defaultOpacity.isFinite ? min(1, max(0, defaultOpacity)) : 0.5
        self.defaultShowsReference = defaultShowsReference
        self.opacity = self.defaultOpacity
        self.showsReference = defaultShowsReference
        camera.onInterruption = { [weak self] in
            guard let self, self.photoData == nil else { return }
            self.generation = UUID()
            self.isReady = false
            self.isBusy = false
            self.adjustmentID = UUID()
            self.isAdjustingCamera = false
            self.zoomWorkerID = UUID()
            self.pendingZoom = nil
            self.isZoomRequestPending = false
            self.errorMessage = PilgrimageCameraError.interrupted.localizedDescription
        }
    }

    func start() async {
        let token = UUID()
        generation = token
        camera.onZoomChanged = { [weak self] value in
            guard let self, self.generation == token, self.isReady, !self.isBusy, value.isFinite,
                  var controls = self.controls, controls.zoomRange.contains(value) else { return }
            controls.zoom = value
            self.controls = controls
        }
        isReady = false
        errorMessage = nil
        permissionDenied = false
        controlError = nil
        controls = nil
        adjustmentID = UUID()
        isAdjustingCamera = false
        zoomWorkerID = UUID()
        pendingZoom = nil
        isZoomRequestPending = false
        do {
            try await camera.requestAccess()
            guard token == generation, !Task.isCancelled, photoData == nil else { return }
            try await camera.start()
            guard token == generation, !Task.isCancelled else { return }
            let snapshot = try await camera.controlSnapshot()
            guard token == generation, !Task.isCancelled else { return }
            controls = snapshot
            isReady = true
        } catch {
            guard token == generation else { return }
            camera.stop()
            permissionDenied = (error as? PilgrimageCameraError) == .denied
            errorMessage = error.localizedDescription
        }
    }

    func stop() {
        generation = UUID()
        isReady = false
        isBusy = false
        adjustmentID = UUID()
        isAdjustingCamera = false
        zoomWorkerID = UUID()
        pendingZoom = nil
        isZoomRequestPending = false
        camera.stop()
    }

    func capture() async {
        guard isReady, !isBusy, !isAdjustingCamera, !isZoomRequestPending else { return }
        let token = generation
        isBusy = true
        errorMessage = nil
        do {
            let data = try await camera.capture(rotationAngle: rotationAngle)
            guard token == generation else { return }
            photoData = data
            stop()
        } catch {
            guard token == generation else { return }
            isBusy = false
            errorMessage = error.localizedDescription
        }
    }

    func requestZoom(_ value: Double, animated: Bool) {
        guard isReady, !isBusy, !isAdjustingCamera, let controls,
              (try? controls.validated(.zoom(value))) != nil else { return }
        pendingZoom = (value, animated)
        guard !isZoomRequestPending else { return }
        isZoomRequestPending = true
        controlError = nil
        let workerID = UUID()
        zoomWorkerID = workerID
        let sessionID = generation
        Task {
            while zoomWorkerID == workerID, sessionID == generation, let next = pendingZoom {
                pendingZoom = nil
                do {
                    try await camera.setZoom(next.value, animated: next.animated)
                } catch {
                    guard zoomWorkerID == workerID, sessionID == generation else { return }
                    pendingZoom = nil
                    controlError = error.localizedDescription
                }
            }
            if zoomWorkerID == workerID { isZoomRequestPending = false }
        }
    }

    func adjustCamera(_ change: CameraControlChange) async {
        guard isReady, !isBusy, !isAdjustingCamera, !isZoomRequestPending, let controls else { return }
        let sessionID = generation
        let requestID = UUID()
        adjustmentID = requestID
        isAdjustingCamera = true
        controlError = nil
        defer { if adjustmentID == requestID { isAdjustingCamera = false } }
        do {
            let change = try controls.validated(change)
            let snapshot = try await camera.apply(change)
            guard sessionID == generation, adjustmentID == requestID, !Task.isCancelled else { return }
            self.controls = snapshot
        } catch {
            guard sessionID == generation, adjustmentID == requestID, !Task.isCancelled else { return }
            controlError = error.localizedDescription
        }
    }

    func resetReference() { opacity = defaultOpacity; showsReference = defaultShowsReference; scale = 1; offset = .zero }

    func moveReference(by translation: CGSize) {
        guard showsReference, translation.width.isFinite, translation.height.isFinite else { return }
        offset.width += translation.width
        offset.height += translation.height
    }

    func scaleReference(by factor: CGFloat) {
        guard showsReference, factor.isFinite, factor > 0 else { return }
        scale = min(4, max(0.25, scale * factor))
    }
}
