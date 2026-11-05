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
    func requestAccess() async throws
    func start() async throws
    func stop()
    func capture(rotationAngle: CGFloat) async throws -> Data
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
    private var generation = UUID()

    init(camera: Camera) {
        self.camera = camera
        camera.onInterruption = { [weak self] in
            guard let self, self.photoData == nil else { return }
            self.isReady = false
            self.errorMessage = PilgrimageCameraError.interrupted.localizedDescription
        }
    }

    func start() async {
        let token = UUID()
        generation = token
        isReady = false
        errorMessage = nil
        permissionDenied = false
        do {
            try await camera.requestAccess()
            guard token == generation, !Task.isCancelled, photoData == nil else { return }
            try await camera.start()
            guard token == generation, !Task.isCancelled else { return }
            isReady = true
        } catch {
            guard token == generation else { return }
            permissionDenied = (error as? PilgrimageCameraError) == .denied
            errorMessage = error.localizedDescription
        }
    }

    func stop() {
        generation = UUID()
        isReady = false
        isBusy = false
        camera.stop()
    }

    func capture() async {
        guard isReady, !isBusy else { return }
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

    func resetReference() { opacity = 0.5; showsReference = true; scale = 1; offset = .zero }
}
