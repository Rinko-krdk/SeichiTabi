import Foundation

nonisolated enum CameraZoomPresets {
    static func values(in range: ClosedRange<Double>) -> [Double] {
        guard range.lowerBound.isFinite, range.upperBound.isFinite, range.lowerBound > 0 else { return [] }
        let options = [1.0, 2.0, 3.0, 5.0].filter { range.contains($0) }
        return options.isEmpty ? [range.lowerBound] : options
    }
}

nonisolated enum CameraFlashMode: String, CaseIterable, Sendable, Identifiable {
    case off, auto, on
    var id: String { rawValue }
    var title: String {
        switch self {
        case .off: "Off"
        case .auto: "Auto"
        case .on: "On"
        }
    }
}

// Hardware .locked can mean either completed one-shot autofocus or explicit manual focus.
nonisolated struct CameraFocusSelection {
    private(set) var isManual = false

    mutating func record(_ change: CameraControlChange) {
        switch change {
        case .manualFocus: isManual = true
        case .automaticFocus, .focus, .reset: isManual = false
        default: break
        }
    }
}

nonisolated struct CameraControlSnapshot: Equatable, Sendable {
    var zoomRange: ClosedRange<Double> = 1...1
    var exposureRange: ClosedRange<Double> = 0...0
    var flashModes: [CameraFlashMode] = [.off]
    var supportsPointFocus = false
    var zoom = 1.0
    var exposureBias = 0.0
    var flash: CameraFlashMode = .off
    var supportsManualExposure = false
    var supportsManualWhiteBalance = false
    var supportsManualFocus = false
    var isoRange: ClosedRange<Double> = 100...100
    var durationRange: ClosedRange<Double> = (1.0 / 60)...(1.0 / 60)
    var iso = 100.0
    var duration = 1.0 / 60
    var temperature = 5000.0
    var tint = 0.0
    var lensPosition = 0.5
    var manualExposure = false
    var manualWhiteBalance = false
    var manualFocus = false

    static let temperatureRange = 2000.0...10000.0
    static let tintRange = -150.0...150.0

    // Temperature/tint conversion can exceed sensor gain limits; never pass those values to AVFoundation.
    static func whiteBalanceGains(red: Double, green: Double, blue: Double, maximum: Double) -> (red: Double, green: Double, blue: Double) {
        let ceiling = maximum.isFinite ? max(1, maximum) : 1
        func bounded(_ value: Double) -> Double { value.isFinite ? min(ceiling, max(1, value)) : 1 }
        return (bounded(red), bounded(green), bounded(blue))
    }

    func validated(_ change: CameraControlChange) throws -> CameraControlChange {
        switch change {
        case .zoom(let value):
            guard value.isFinite, zoomRange.contains(value) else { throw CameraControlError.outOfRange }
        case .exposure(let value):
            guard !manualExposure else { throw CameraControlError.unsupported }
            guard value.isFinite, exposureRange.contains(value) else { throw CameraControlError.outOfRange }
        case .flash(let value):
            guard flashModes.contains(value) else { throw CameraControlError.unsupported }
        case .focus(let x, let y):
            guard supportsPointFocus, !manualFocus else { throw CameraControlError.unsupported }
            guard x.isFinite, y.isFinite, (0...1).contains(x), (0...1).contains(y) else {
                throw CameraControlError.outOfRange
            }
        case .lockExposure, .automaticExposure:
            guard supportsManualExposure else { throw CameraControlError.unsupported }
        case .manualExposure(let iso, let duration):
            guard supportsManualExposure, manualExposure else { throw CameraControlError.unsupported }
            guard iso.isFinite, duration.isFinite, isoRange.contains(iso), durationRange.contains(duration) else {
                throw CameraControlError.outOfRange
            }
        case .whiteBalance(let temperature, let tint):
            guard supportsManualWhiteBalance else { throw CameraControlError.unsupported }
            guard temperature.isFinite, tint.isFinite, Self.temperatureRange.contains(temperature), Self.tintRange.contains(tint) else {
                throw CameraControlError.outOfRange
            }
        case .automaticWhiteBalance:
            guard supportsManualWhiteBalance else { throw CameraControlError.unsupported }
        case .manualFocus(let value):
            guard supportsManualFocus else { throw CameraControlError.unsupported }
            guard value.isFinite, (0...1).contains(value) else { throw CameraControlError.outOfRange }
        case .automaticFocus:
            guard supportsManualFocus else { throw CameraControlError.unsupported }
        case .reset: break
        }
        return change
    }
}

nonisolated enum CameraControlChange: Equatable, Sendable {
    case zoom(Double), exposure(Double), flash(CameraFlashMode)
    case focus(x: Double, y: Double)
    case reset
    case lockExposure, automaticExposure
    case manualExposure(iso: Double, duration: Double)
    case whiteBalance(temperature: Double, tint: Double), automaticWhiteBalance
    case manualFocus(Double), automaticFocus
}

nonisolated enum CameraControlError: LocalizedError {
    case unsupported, outOfRange
    var errorDescription: String? {
        switch self {
        case .unsupported: "This camera doesn't support that control."
        case .outOfRange: "The requested camera setting is outside this device's supported range."
        }
    }
}
