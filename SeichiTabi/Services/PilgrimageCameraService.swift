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
    private var device: AVCaptureDevice?
    private var flashMode: CameraFlashMode = .off
    private var exposureBias = 0.0
    private var focusSelection = CameraFocusSelection()
    private var controlRequests: [UUID: CheckedContinuation<CameraControlSnapshot, Error>] = [:]
    private var zoomObservation: NSKeyValueObservation?
    private var zoomValueObservation: NSKeyValueObservation?
    private var pending: CheckedContinuation<Data, Error>?
    private var captureID: Int64?
    private var processedPhoto: Result<Data, Error>?
    private var observers: [NSObjectProtocol] = []
    var onInterruption: (@MainActor @Sendable () -> Void)?
    private let zoomCallbackLock = NSLock()
    private var zoomCallback: (@MainActor @Sendable (Double) -> Void)?
    nonisolated var onZoomChanged: (@MainActor @Sendable (Double) -> Void)? {
        get { zoomCallbackLock.withLock { zoomCallback } }
        set { zoomCallbackLock.withLock { zoomCallback = newValue } }
    }

    override init() {
        super.init()
        for name in [AVCaptureSession.wasInterruptedNotification, AVCaptureSession.runtimeErrorNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: session, queue: nil) { [weak self] _ in
                guard let self else { return }
                self.queue.async { [self] in
                    self.finish(.failure(Failure.interrupted))
                    self.cancelControlRequests(with: Failure.interrupted)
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
            queue.async { [self] in
                do {
                    if !self.configured { try self.configure() }
                    guard !self.session.isInterrupted else { throw Failure.interrupted }
                    if !self.session.isRunning { self.session.startRunning() }
                    guard self.session.isRunning else { throw Failure.unavailable }
                    if let device = self.device, self.zoomValueObservation == nil {
                        self.zoomValueObservation = device.observe(\.videoZoomFactor, options: [.new]) { [weak self] _, change in
                            guard let value = change.newValue else { return }
                            let callback = self?.onZoomChanged
                            Task { @MainActor in callback?(Double(value)) }
                        }
                    }
                    continuation.resume()
                } catch { continuation.resume(throwing: error) }
            }
        }
    }

    func setZoom(_ value: Double, animated: Bool) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async { [self] in
                do {
                    guard pending == nil, let device else { throw Failure.interrupted }
                    _ = try snapshot().validated(.zoom(value))
                    try device.lockForConfiguration()
                    defer { device.unlockForConfiguration() }
                    if animated { device.ramp(toVideoZoomFactor: CGFloat(value), withRate: 3) }
                    else { device.videoZoomFactor = CGFloat(value) }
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
        self.device = device
        configured = true
    }

    func controlSnapshot() async throws -> CameraControlSnapshot {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do { continuation.resume(returning: try self.snapshot()) }
                catch { continuation.resume(throwing: error) }
            }
        }
    }

    private func snapshot() throws -> CameraControlSnapshot {
        guard let device, session.isRunning, !session.isInterrupted else { throw Failure.interrupted }
        let supportsExposure = device.isExposureModeSupported(.continuousAutoExposure)
        let flashModes = CameraFlashMode.allCases.filter { output.supportedFlashModes.contains(avFlash($0)) }
        var snapshot = CameraControlSnapshot(
            zoomRange: Double(device.minAvailableVideoZoomFactor)...Double(device.maxAvailableVideoZoomFactor),
            exposureRange: supportsExposure ? Double(device.minExposureTargetBias)...Double(device.maxExposureTargetBias) : 0...0,
            flashModes: flashModes,
            supportsPointFocus: device.isFocusPointOfInterestSupported && (device.isFocusModeSupported(.autoFocus) || device.isFocusModeSupported(.continuousAutoFocus)),
            zoom: Double(device.videoZoomFactor), exposureBias: exposureBias, flash: flashMode)
        snapshot.supportsManualExposure = device.isExposureModeSupported(.custom) && supportsExposure
        snapshot.supportsManualFocus = device.isLockingFocusWithCustomLensPositionSupported && device.isFocusModeSupported(.continuousAutoFocus)
        snapshot.supportsManualWhiteBalance = device.isLockingWhiteBalanceWithCustomDeviceGainsSupported && device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance)
        snapshot.isoRange = Double(device.activeFormat.minISO)...Double(device.activeFormat.maxISO)
        snapshot.durationRange = CMTimeGetSeconds(device.activeFormat.minExposureDuration)...CMTimeGetSeconds(device.activeFormat.maxExposureDuration)
        snapshot.iso = Double(device.iso)
        snapshot.duration = CMTimeGetSeconds(device.exposureDuration)
        snapshot.lensPosition = Double(device.lensPosition)
        snapshot.manualExposure = device.exposureMode == .custom
        snapshot.manualWhiteBalance = device.whiteBalanceMode == .locked
        snapshot.manualFocus = focusSelection.isManual
        let balance = device.temperatureAndTintValues(for: device.deviceWhiteBalanceGains)
        snapshot.temperature = Double(balance.temperature)
        snapshot.tint = Double(balance.tint)
        return snapshot
    }

    func apply(_ change: CameraControlChange) async throws -> CameraControlSnapshot {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                let requestID = UUID()
                self.controlRequests[requestID] = continuation
                do {
                    guard self.pending == nil, let device = self.device else { throw Failure.interrupted }
                    let current = try self.snapshot()
                    let change = try current.validated(change)
                    try device.lockForConfiguration()
                    defer { device.unlockForConfiguration() }
                    // Resume only after asynchronous device settings reach a frame. The UI blocks capture until then.
                    let completed: @Sendable (CMTime) -> Void = { _ in
                        self.queue.async { self.finishControlRequest(requestID) }
                    }
                    var waitsForDevice = false
                    switch change {
                    case .zoom(let value):
                        device.ramp(toVideoZoomFactor: CGFloat(value), withRate: 4)
                        if device.isRampingVideoZoom {
                            waitsForDevice = true
                            self.zoomObservation = device.observe(\.isRampingVideoZoom, options: [.new]) { [weak self] device, _ in
                                guard !device.isRampingVideoZoom else { return }
                                self?.queue.async { [weak self] in self?.finishControlRequest(requestID) }
                            }
                            // The ramp can finish before observation is installed.
                            if !device.isRampingVideoZoom { self.finishControlRequest(requestID) }
                        }
                    case .exposure(let value):
                        device.setExposureTargetBias(Float(value), completionHandler: completed)
                        self.exposureBias = value
                        waitsForDevice = true
                    case .flash(let mode): self.flashMode = mode
                    case .focus(let x, let y):
                        device.focusPointOfInterest = CGPoint(x: x, y: y)
                        device.focusMode = device.isFocusModeSupported(.autoFocus) ? .autoFocus : .continuousAutoFocus
                        if !current.manualExposure, device.isExposurePointOfInterestSupported, device.isExposureModeSupported(.continuousAutoExposure) {
                            device.exposurePointOfInterest = CGPoint(x: x, y: y)
                            device.exposureMode = .continuousAutoExposure
                        }
                    case .reset:
                        device.videoZoomFactor = CGFloat(min(current.zoomRange.upperBound, max(current.zoomRange.lowerBound, 1)))
                        if device.isExposureModeSupported(.continuousAutoExposure) {
                            device.exposureMode = .continuousAutoExposure
                            let bias = min(current.exposureRange.upperBound, max(current.exposureRange.lowerBound, 0))
                            device.setExposureTargetBias(Float(bias), completionHandler: nil)
                            self.exposureBias = bias
                            if device.isExposurePointOfInterestSupported { device.exposurePointOfInterest = CGPoint(x: 0.5, y: 0.5) }
                        }
                        if device.isFocusModeSupported(.continuousAutoFocus) {
                            if device.isFocusPointOfInterestSupported { device.focusPointOfInterest = CGPoint(x: 0.5, y: 0.5) }
                            device.focusMode = .continuousAutoFocus
                        }
                        if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                            device.whiteBalanceMode = .continuousAutoWhiteBalance
                        }
                        self.flashMode = .off
                    case .lockExposure:
                        device.setExposureModeCustom(duration: AVCaptureDevice.currentExposureDuration, iso: AVCaptureDevice.currentISO, completionHandler: completed)
                        waitsForDevice = true
                    case .manualExposure(let iso, let duration):
                        let time = CMTime(seconds: duration, preferredTimescale: 1_000_000_000)
                        let safeTime = CMTimeMaximum(device.activeFormat.minExposureDuration, CMTimeMinimum(device.activeFormat.maxExposureDuration, time))
                        device.setExposureModeCustom(duration: safeTime,
                            iso: min(device.activeFormat.maxISO, max(device.activeFormat.minISO, Float(iso))), completionHandler: completed)
                        waitsForDevice = true
                    case .automaticExposure:
                        device.exposureMode = .continuousAutoExposure
                    case .whiteBalance(let temperature, let tint):
                        let values = AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(temperature: Float(temperature), tint: Float(tint))
                        let gains = device.deviceWhiteBalanceGains(for: values)
                        let safe = CameraControlSnapshot.whiteBalanceGains(red: Double(gains.redGain), green: Double(gains.greenGain),
                            blue: Double(gains.blueGain), maximum: Double(device.maxWhiteBalanceGain))
                        let bounded = AVCaptureDevice.WhiteBalanceGains(redGain: Float(safe.red), greenGain: Float(safe.green), blueGain: Float(safe.blue))
                        device.setWhiteBalanceModeLocked(with: bounded, completionHandler: completed)
                        waitsForDevice = true
                    case .automaticWhiteBalance:
                        device.whiteBalanceMode = .continuousAutoWhiteBalance
                    case .manualFocus(let position):
                        device.setFocusModeLocked(lensPosition: Float(position), completionHandler: completed)
                        waitsForDevice = true
                    case .automaticFocus:
                        device.focusMode = .continuousAutoFocus
                    }
                    self.focusSelection.record(change)
                    if !waitsForDevice { self.finishControlRequest(requestID) }
                } catch { self.finishControlRequest(requestID, error: error) }
            }
        }
    }

    private func finishControlRequest(_ id: UUID, error: Error? = nil) {
        guard let continuation = controlRequests.removeValue(forKey: id) else { return }
        zoomObservation = nil
        if let error { continuation.resume(throwing: error) }
        else {
            do { continuation.resume(returning: try snapshot()) }
            catch { continuation.resume(throwing: error) }
        }
    }

    private func cancelControlRequests(with error: Error) {
        zoomObservation = nil
        let requests = Array(controlRequests.values)
        controlRequests.removeAll()
        requests.forEach { $0.resume(throwing: error) }
    }

    private func avFlash(_ mode: CameraFlashMode) -> AVCaptureDevice.FlashMode {
        switch mode {
        case .off: .off
        case .auto: .auto
        case .on: .on
        }
    }

    func stop() {
        queue.async {
            self.finish(.failure(CancellationError()))
            self.cancelControlRequests(with: CancellationError())
            self.zoomValueObservation = nil
            if let device = self.device, device.isRampingVideoZoom {
                do {
                    try device.lockForConfiguration()
                    device.videoZoomFactor = device.videoZoomFactor
                    device.unlockForConfiguration()
                } catch { /* Stopping the session still takes priority. */ }
            }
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
                do {
                    if let device = self.device, device.isRampingVideoZoom {
                        try device.lockForConfiguration()
                        device.videoZoomFactor = device.videoZoomFactor
                        device.unlockForConfiguration()
                    }
                } catch {
                    continuation.resume(throwing: error)
                    return
                }
                if connection.isVideoRotationAngleSupported(rotationAngle) { connection.videoRotationAngle = rotationAngle }
                let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
                settings.photoQualityPrioritization = self.device?.exposureMode == .custom ? .speed : .balanced
                let flash = self.avFlash(self.flashMode)
                guard self.output.supportedFlashModes.contains(flash) else {
                    continuation.resume(throwing: CameraControlError.unsupported)
                    return
                }
                settings.flashMode = flash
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
                self.processedPhoto = .success(try SpotPhotoEncoding.jpeg(from: data, maxPixelSize: 3000))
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
