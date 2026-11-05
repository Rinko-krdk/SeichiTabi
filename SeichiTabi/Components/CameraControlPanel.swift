import SwiftUI

struct CameraControlPanel: View {
    let snapshot: CameraControlSnapshot
    let onChange: (CameraControlChange) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Camera Controls").font(.headline)
            CameraParameterSlider(title: "Camera Zoom", value: snapshot.zoom, range: snapshot.zoomRange, logarithmic: true,
                format: { "\($0.formatted(.number.precision(.fractionLength(1))))×" }) { onChange(.zoom($0)) }
            if !snapshot.manualExposure {
                CameraParameterSlider(title: "Exposure Compensation", value: snapshot.exposureBias, range: snapshot.exposureRange,
                    format: { "\($0.formatted(.number.precision(.fractionLength(1)))) EV" }) { onChange(.exposure($0)) }
            }
            if snapshot.flashModes.count > 1 {
                VStack(alignment: .leading) {
                    Text("Flash")
                    Picker("Flash", selection: Binding(get: { snapshot.flash }, set: { onChange(.flash($0)) })) {
                        ForEach(snapshot.flashModes) { mode in Text(mode.title).tag(mode) }
                    }
                    .pickerStyle(.segmented)
                }
            }
            if snapshot.supportsPointFocus && !snapshot.manualFocus {
                Text("Tap the camera image to focus. Drag or pinch to align the reference image.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("Focus at Center", systemImage: "viewfinder") { onChange(.focus(x: 0.5, y: 0.5)) }
                    .frame(minHeight: 44)
            }
            if snapshot.supportsManualExposure || snapshot.supportsManualWhiteBalance || snapshot.supportsManualFocus {
                DisclosureGroup("Professional Controls") {
                    VStack(alignment: .leading, spacing: 16) {
                        exposureControls
                        whiteBalanceControls
                        focusControls
                    }
                    .padding(.top, 12)
                }
            }
            Button("Reset Camera Controls", systemImage: "arrow.counterclockwise") { onChange(.reset) }
                .frame(minHeight: 44)
            Text("Only controls supported by this camera are shown. Settings apply to this camera session; reference alignment is separate.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: 540)
    }

    @ViewBuilder private var exposureControls: some View {
        if snapshot.supportsManualExposure {
            Toggle("Manual Exposure", isOn: Binding(get: { snapshot.manualExposure }, set: {
                onChange($0 ? .lockExposure : .automaticExposure)
            }))
            if snapshot.manualExposure {
                CameraParameterSlider(title: "ISO", value: snapshot.iso, range: snapshot.isoRange, logarithmic: true,
                    format: { $0.formatted(.number.precision(.fractionLength(0))) }) {
                    onChange(.manualExposure(iso: $0, duration: snapshot.duration))
                }
                CameraParameterSlider(title: "Shutter", value: snapshot.duration, range: snapshot.durationRange, logarithmic: true,
                    format: { value in
                        value < 1 ? "1/\((1 / value).formatted(.number.precision(.fractionLength(0)))) s"
                            : "\(value.formatted(.number.precision(.fractionLength(2)))) s"
                    }) { onChange(.manualExposure(iso: snapshot.iso, duration: $0)) }
                Text("Manual exposure fixes ISO and shutter speed. Automatic exposure compensation is unavailable until you turn it off. Longer exposures may delay capture. Manual captures prioritize honoring these settings over multi-frame processing.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var whiteBalanceControls: some View {
        if snapshot.supportsManualWhiteBalance {
            Toggle("Manual White Balance", isOn: Binding(get: { snapshot.manualWhiteBalance }, set: {
                onChange($0 ? .whiteBalance(temperature: boundedTemperature, tint: boundedTint) : .automaticWhiteBalance)
            }))
            if snapshot.manualWhiteBalance {
                CameraParameterSlider(title: "Temperature", value: boundedTemperature, range: CameraControlSnapshot.temperatureRange,
                    format: { "\($0.formatted(.number.precision(.fractionLength(0)))) K" }) {
                    onChange(.whiteBalance(temperature: $0, tint: boundedTint))
                }
                CameraParameterSlider(title: "Tint", value: boundedTint, range: CameraControlSnapshot.tintRange,
                    format: { $0.formatted(.number.precision(.fractionLength(0))) }) {
                    onChange(.whiteBalance(temperature: boundedTemperature, tint: $0))
                }
                Text("The camera may limit temperature and tint to its supported sensor gains.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var focusControls: some View {
        if snapshot.supportsManualFocus {
            Toggle("Manual Focus", isOn: Binding(get: { snapshot.manualFocus }, set: {
                onChange($0 ? .manualFocus(snapshot.lensPosition) : .automaticFocus)
            }))
            if snapshot.manualFocus {
                CameraParameterSlider(title: "Lens Position · Near → Far", value: snapshot.lensPosition, range: 0...1,
                    format: { $0.formatted(.number.precision(.fractionLength(2))) }) { onChange(.manualFocus($0)) }
                Text("Lens position is device-specific and isn't a distance in meters. Turn off Manual Focus to use tap-to-focus again.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var boundedTemperature: Double {
        min(CameraControlSnapshot.temperatureRange.upperBound, max(CameraControlSnapshot.temperatureRange.lowerBound, snapshot.temperature))
    }
    private var boundedTint: Double {
        min(CameraControlSnapshot.tintRange.upperBound, max(CameraControlSnapshot.tintRange.lowerBound, snapshot.tint))
    }
}

struct CameraParameterSlider: View {
    let title: String
    let value: Double
    let range: ClosedRange<Double>
    var logarithmic = false
    let format: (Double) -> String
    let onCommit: (Double) -> Void
    @State private var draft = 0.0
    @State private var editing = false

    private var sliderRange: ClosedRange<Double> {
        logarithmic ? log2(range.lowerBound)...log2(range.upperBound) : range
    }
    private var sliderValue: Binding<Double> {
        Binding(get: { logarithmic ? log2(max(range.lowerBound, draft)) : draft }, set: {
            draft = logarithmic ? pow(2, $0) : $0
        })
    }

    var body: some View {
        if range.lowerBound < range.upperBound {
            VStack(alignment: .leading) {
                HStack {
                    Text(title).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Text(format(draft)).monospacedDigit().foregroundStyle(.secondary)
                }
                Slider(value: sliderValue, in: sliderRange) { editing in
                    self.editing = editing
                    if !editing { commit() }
                }
                .accessibilityLabel(title)
                .accessibilityValue(format(draft))
                .accessibilityAdjustableAction { direction in
                    let step = (sliderRange.upperBound - sliderRange.lowerBound) / 50
                    switch direction {
                    case .increment: sliderValue.wrappedValue = min(sliderRange.upperBound, sliderValue.wrappedValue + step)
                    case .decrement: sliderValue.wrappedValue = max(sliderRange.lowerBound, sliderValue.wrappedValue - step)
                    @unknown default: return
                    }
                    commit()
                }
            }
            .onAppear { synchronize() }
            .onChange(of: value) { if !editing { synchronize() } }
        }
    }

    private func synchronize() { draft = min(range.upperBound, max(range.lowerBound, value)) }
    private func commit() {
        draft = min(range.upperBound, max(range.lowerBound, draft))
        onCommit(draft)
    }
}
