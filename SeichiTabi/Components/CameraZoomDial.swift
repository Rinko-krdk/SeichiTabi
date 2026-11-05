import SwiftUI

// A semicircular scale with continuous, coalesced camera updates.
struct CameraZoomDial: View {
    let value: Double
    let range: ClosedRange<Double>
    let onUpdate: (Double) -> Void
    @State private var draft = 1.0
    @State private var isDragging = false

    private var fraction: Double {
        (log(draft) - log(range.lowerBound)) / (log(range.upperBound) - log(range.lowerBound))
    }

    var body: some View {
        GeometryReader { geometry in
            let center = CGPoint(x: geometry.size.width / 2, y: geometry.size.height - 15)
            let radius = max(1, min(geometry.size.width / 2 - 25, geometry.size.height - 25))
            ZStack {
                Path { path in
                    path.addArc(center: center, radius: radius, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
                    for tick in 0...20 {
                        let angle = Double.pi * Double(tick) / 20
                        let inner = radius - (tick.isMultiple(of: 5) ? 14 : 8)
                        path.move(to: CGPoint(x: center.x - cos(angle) * radius, y: center.y - sin(angle) * radius))
                        path.addLine(to: CGPoint(x: center.x - cos(angle) * inner, y: center.y - sin(angle) * inner))
                    }
                }
                .stroke(.white.opacity(0.65), lineWidth: 1)
                let angle = Double.pi * min(1, max(0, fraction))
                Circle().fill(.yellow).frame(width: 8, height: 8)
                    .position(x: center.x - cos(angle) * radius, y: center.y - sin(angle) * radius)
                Text("\(draft.formatted(.number.precision(.fractionLength(1))))×")
                    .font(.title3.monospacedDigit().weight(.semibold))
                    .position(x: center.x, y: center.y - 32)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { gesture in
                    isDragging = true
                    let angle = atan2(Double(gesture.location.x - center.x), Double(center.y - gesture.location.y))
                    let position = min(1, max(0, (angle + .pi / 2) / .pi))
                    draft = exp(log(range.lowerBound) + position * (log(range.upperBound) - log(range.lowerBound)))
                    onUpdate(min(range.upperBound, max(range.lowerBound, draft)))
                }
                .onEnded { _ in
                    isDragging = false
                    onUpdate(min(range.upperBound, max(range.lowerBound, draft)))
                })
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Zoom dial")
        .accessibilityValue("\(draft.formatted(.number.precision(.fractionLength(1)))) times")
        .accessibilityAdjustableAction { direction in
            let delta: Double
            switch direction {
            case .increment: delta = 0.05
            case .decrement: delta = -0.05
            @unknown default: return
            }
            let next = min(1, max(0, fraction + delta))
            draft = exp(log(range.lowerBound) + next * (log(range.upperBound) - log(range.lowerBound)))
            onUpdate(draft)
        }
        .onAppear { draft = min(range.upperBound, max(range.lowerBound, value)) }
        .onChange(of: value) { if !isDragging { draft = min(range.upperBound, max(range.lowerBound, value)) } }
    }
}
