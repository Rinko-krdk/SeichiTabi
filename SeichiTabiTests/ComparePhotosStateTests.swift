import CoreGraphics
import Testing
@testable import SeichiTabi

struct ComparePhotosStateTests {
    @Test func swappingKeepsFooterPreference() {
        var state = ComparePhotosState()
        #expect(state.includesFooter)
        #expect(state.imageOrder == .referenceFirst)
        state.includesFooter = false
        state.swapOrder()
        #expect(state.imageOrder == .realPhotoFirst)
        #expect(!state.includesFooter)
    }
}

extension ComparePhotosStateTests {
    @Test func matchFillsAndClampsPanWithoutStretching() {
        var crop = ComparisonCrop()
        crop.scale = 2
        crop.offset.x = 99
        crop.offset.y = -99
        let frame = crop.geometry(photoRatio: 2, referenceRatio: 0.5)
        #expect(frame.height == 0.5)
        #expect(frame.imageWidth == 2)
        #expect(frame.imageHeight == 4)
        #expect(frame.offset.x == 0.5)
        #expect(frame.offset.y == -1.75)
    }

    @Test func freeHeightAndZoomAreBoundedAndResetKeepsMode() {
        var crop = ComparisonCrop(mode: .free, freeHeight: 12, scale: 0.2)
        let frame = crop.geometry(photoRatio: 0.5, referenceRatio: 0.75)
        #expect(frame.height == 3)
        #expect(frame.imageHeight == 3)
        #expect(frame.imageWidth == 6)
        crop.reset()
        #expect(crop.mode == .free)
        #expect(crop.geometry(photoRatio: 0.5, referenceRatio: 0.75).height == 0.75)
        crop.mode = .original
        let original = crop.geometry(photoRatio: 0.5, referenceRatio: 0.75)
        #expect(original.height == original.imageHeight)
        #expect(original.imageWidth == 1)
    }
}
