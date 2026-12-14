import SwiftUI

struct ComparisonCropControls: View {
    @Binding var crop: ComparisonCrop
    let width: CGFloat
    let photoRatio: CGFloat
    let referenceRatio: CGFloat

    @State private var gestureStart: ComparisonCrop?
    @State private var heightStart: CGFloat?

    var body: some View {
        Rectangle()
            .fill(.clear)
            .contentShape(Rectangle())
            .overlay {
                Canvas { context, size in
                    var lines = Path()
                    for fraction in [1.0 / 3, 2.0 / 3] {
                        let x = size.width * fraction
                        let y = size.height * fraction
                        lines.move(to: CGPoint(x: x, y: 0))
                        lines.addLine(to: CGPoint(x: x, y: size.height))
                        lines.move(to: CGPoint(x: 0, y: y))
                        lines.addLine(to: CGPoint(x: size.width, y: y))
                    }
                    context.stroke(lines, with: .color(.white.opacity(0.65)), lineWidth: 1)
                }
                .allowsHitTesting(false)
            }
            .overlay { Rectangle().strokeBorder(.white, lineWidth: 2).allowsHitTesting(false) }
            .highPriorityGesture(manipulation)
            .overlay(alignment: .bottom) {
                if crop.mode == .free {
                    Capsule()
                        .fill(.white)
                        .frame(width: 40, height: 5)
                        .frame(width: 64, height: 36)
                        .contentShape(Rectangle())
                        .highPriorityGesture(resize)
                        .accessibilityLabel("Crop height")
                        .accessibilityAdjustableAction { direction in
                            switch direction {
                            case .increment: setHeight(geometry(for: crop).height + 0.1)
                            case .decrement: setHeight(geometry(for: crop).height - 0.1)
                            @unknown default: break
                            }
                        }
                }
            }
    }

    private var manipulation: some Gesture {
        DragGesture(coordinateSpace: .global)
            .simultaneously(with: MagnifyGesture())
            .onChanged { value in
                let start = gestureStart ?? crop
                gestureStart = start
                let translation = value.first?.translation ?? .zero
                var proposed = start
                proposed.scale = min(5, max(1, start.scale * (value.second?.magnification ?? 1)))
                proposed.offset = CGPoint(x: start.offset.x + translation.width / width,
                                          y: start.offset.y + translation.height / width)
                proposed.offset = geometry(for: proposed).offset
                crop = proposed
            }
            .onEnded { _ in gestureStart = nil }
    }

    private var resize: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { value in
                let start = heightStart ?? geometry(for: crop).height
                heightStart = start
                setHeight(start + value.translation.height / width)
            }
            .onEnded { _ in heightStart = nil }
    }

    private func setHeight(_ height: CGFloat) {
        crop.freeHeight = ComparisonCrop.boundedHeight(height)
        crop.offset = geometry(for: crop).offset
    }

    private func geometry(for crop: ComparisonCrop) -> ComparisonCrop.Geometry {
        crop.geometry(photoRatio: photoRatio, referenceRatio: referenceRatio)
    }
}
