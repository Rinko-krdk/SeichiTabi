import CoreGraphics
import Foundation

nonisolated struct ComparePhotosState: Equatable, Sendable {
    enum ImageOrder: String, CaseIterable, Sendable {
        case referenceFirst, realPhotoFirst

        var toggled: Self {
            self == .referenceFirst ? .realPhotoFirst : .referenceFirst
        }
    }

    var crop = ComparisonCrop()
    var includesFooter = true
    var imageOrder = ImageOrder.referenceFirst

    mutating func swapOrder() {
        imageOrder = imageOrder.toggled
    }
}

/// All distances are measured in units of the shared photo width.
nonisolated struct ComparisonCrop: Equatable, Sendable {
    enum Mode: String, CaseIterable, Sendable {
        case original = "Original"
        case match = "Match"
        case free = "Free"
    }

    var mode = Mode.match
    var freeHeight: CGFloat?
    var scale: CGFloat = 1
    var offset: CGPoint = .zero

    struct Geometry: Sendable {
        let height: CGFloat
        let imageWidth: CGFloat
        let imageHeight: CGFloat
        let offset: CGPoint
    }

    static func boundedHeight(_ height: CGFloat) -> CGFloat {
        min(3, max(0.25, height))
    }

    func geometry(photoRatio: CGFloat, referenceRatio: CGFloat) -> Geometry {
        let height: CGFloat
        switch mode {
        case .original: height = photoRatio
        case .match: height = referenceRatio
        case .free: height = Self.boundedHeight(freeHeight ?? referenceRatio)
        }
        let imageWidth = max(1, height / photoRatio) * min(5, max(1, scale))
        let imageHeight = imageWidth * photoRatio
        let xLimit = max(0, (imageWidth - 1) / 2)
        let yLimit = max(0, (imageHeight - height) / 2)
        return Geometry(height: height, imageWidth: imageWidth, imageHeight: imageHeight,
                        offset: CGPoint(x: min(xLimit, max(-xLimit, offset.x)),
                                        y: min(yLimit, max(-yLimit, offset.y))))
    }

    mutating func reset() {
        self = ComparisonCrop(mode: mode)
    }
}
