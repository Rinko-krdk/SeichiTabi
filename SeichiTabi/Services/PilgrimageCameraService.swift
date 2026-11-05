import AVFoundation
import Foundation

// All mutable capture state and blocking session operations are confined to queue.
// The session is exposed only for AVCaptureVideoPreviewLayer attachment on MainActor.
nonisolated final class PilgrimageCameraService: NSObject, PilgrimageCameraCapturing, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    typealias Failure = PilgrimageCameraError

    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "SeichiTabi.camera", qos: .userInitiated)
    private let output = AVCapturePhotoOutput()
    private var configured = false
    private var pending: CheckedContinuation<Data, Error>?
    private var captureID: Int64?
    private var processedPhoto: Result<Data, Error>?
    private var observers: [NSObjectProtocol] = []
    var onInterruption: (@MainActor @Sendable () -> Void)?

    override init() {
        super.init()
        for name in [AVCaptureSession.wasInterruptedNotification, AVCaptureSession.runtimeErrorNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: session, queue: nil) { [weak self] _ in
                guard let self else { return }
                self.queue.async { [self] in
                    self.finish(.failure(Failure.interrupted))
                    Task { @MainActor [weak self] in self?.onInterruption?() }
                }
            })
        }
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    func requestAccess() async throws {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return
        case .notDetermined:
            guard await AVCaptureDevice.requestAccess(for: .video) else { throw Failure.denied }
        default: throw Failure.denied
        }
    }

    func start() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    if !self.configured { try self.configure() }
                    guard !self.session.isInterrupted else { throw Failure.interrupted }
                    if !self.session.isRunning { self.session.startRunning() }
                    guard self.session.isRunning else { throw Failure.unavailable }
                    continuation.resume()
                } catch { continuation.resume(throwing: error) }
            }
        }
    }

    private func configure() throws {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            throw Failure.unavailable
        }
        let input = try AVCaptureDeviceInput(device: device)
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .photo
        guard session.canAddInput(input) else { throw Failure.unavailable }
        session.addInput(input)
        guard session.canAddOutput(output) else {
            session.removeInput(input)
            throw Failure.unavailable
        }
        session.addOutput(output)
        output.maxPhotoQualityPrioritization = .balanced
        configured = true
    }

    func stop() {
        queue.async {
            self.finish(.failure(CancellationError()))
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    func capture(rotationAngle: CGFloat) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                guard self.pending == nil, self.session.isRunning, !self.session.isInterrupted,
                      let connection = self.output.connection(with: .video) else {
                    continuation.resume(throwing: Failure.interrupted)
                    return
                }
                if connection.isVideoRotationAngleSupported(rotationAngle) { connection.videoRotationAngle = rotationAngle }
                let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
                settings.photoQualityPrioritization = .balanced
                self.pending = continuation
                self.captureID = settings.uniqueID
                self.output.capturePhoto(with: settings, delegate: self)
            }
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let id = photo.resolvedSettings.uniqueID
        let data = error == nil ? photo.fileDataRepresentation() : nil
        queue.async {
            guard self.captureID == id else { return }
            do {
                guard let data else { throw error ?? Failure.captureFailed }
                self.processedPhoto = .success(try SpotPhotoEncoding.jpeg(from: data))
            } catch { self.processedPhoto = .failure(error) }
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
        let id = resolvedSettings.uniqueID
        queue.async {
            guard self.captureID == id else { return }
            // Wait for the entire request before allowing retake/new capture.
            if let error { self.finish(.failure(error)) }
            else { self.finish(self.processedPhoto ?? .failure(Failure.captureFailed)) }
        }
    }

    private func finish(_ result: Result<Data, Error>) {
        let continuation = pending
        pending = nil
        captureID = nil
        processedPhoto = nil
        continuation?.resume(with: result)
    }
}
