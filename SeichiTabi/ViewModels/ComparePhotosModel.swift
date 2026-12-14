import Foundation
import Observation
import PhotosUI
import SwiftUI
import UIKit

/// Everything the comparison screen needs from its entry point.
@MainActor
struct ComparePhotosInput {
    /// Atlas reference to import automatically. Custom places have no key.
    var referencePoint: AnitabiSourceKey?
    /// The Atlas session when the entry point has one; Place Detail does not.
    var atlas: AtlasViewModel?
    /// A photo already saved on the place, used as the initial real photo.
    var savedPhotoData: Data?
    var placeName: String
    var workName: String?
}

/// One Compare Photos session. All state is in memory and discarded on exit.
@Observable
@MainActor
final class ComparePhotosModel {
    enum LoadStatus: Equatable {
        case idle, loading, loaded, unavailable
        case failed(String)
    }

    /// Original bytes plus the bounded image used by the screen and export.
    struct ComparisonImage {
        let data: Data
        let preview: UIImage
    }

    let input: ComparePhotosInput
    private(set) var resolvedWorkName: String?

    var exportBlockReason: String? {
        if referenceStatus == .loading || realPhotoStatus == .loading {
            return String(localized: "Wait for the photos to finish loading.")
        }
        guard let reference, !reference.data.isEmpty else {
            return String(localized: "Choose a valid reference image to export.")
        }
        guard let realPhoto, !realPhoto.data.isEmpty else {
            return String(localized: "Choose a valid real photo to export.")
        }
        return nil
    }
    private(set) var referenceCredit: String?
    private(set) var photoMetadata = ComparisonImageData.CaptureMetadata()
    var state = ComparePhotosState()
    private(set) var reference: ComparisonImage?
    private(set) var realPhoto: ComparisonImage?
    private(set) var referenceStatus: LoadStatus = .idle
    private(set) var realPhotoStatus: LoadStatus = .idle

    // Rapid replacement must never let an older load overwrite the latest choice.
    private var referenceGeneration = 0
    private var realPhotoGeneration = 0
    private var hasPrepared = false

    var canCompare: Bool { reference != nil && realPhoto != nil }

    init(input: ComparePhotosInput) {
        self.input = input
    }

    func prepare() async {
        guard !hasPrepared else { return }
        hasPrepared = true
        async let saved: Void = loadSavedPhoto()
        await loadReference()
        if input.workName == nil, let key = input.referencePoint {
            let store = input.atlas?.store ?? AtlasCatalogueStore.local()
            resolvedWorkName = (try? await store.loadIndex())?.worksByID[key.bangumiID]?.title
        }
        await saved
    }

    func loadReference() async {
        guard let point = input.referencePoint else {
            referenceGeneration += 1
            referenceStatus = .unavailable
            return
        }
        referenceGeneration += 1
        let generation = referenceGeneration
        referenceStatus = .loading
        do {
            let loaded = try await ComparisonReferenceLoader(point: point, atlas: input.atlas).load()
            guard generation == referenceGeneration, !Task.isCancelled else { return }
            guard let loaded else {
                referenceStatus = .unavailable
                return
            }
            let image = try await Self.decode(loaded.data)
            guard generation == referenceGeneration, !Task.isCancelled else { return }
            reference = image
            referenceCredit = loaded.credit
            referenceStatus = .loaded
        } catch {
            guard generation == referenceGeneration, !Task.isCancelled else { return }
            referenceStatus = .failed(Self.message(for: error))
        }
    }

    func replacePhoto(with item: PhotosPickerItem) async {
        realPhotoGeneration += 1
        let generation = realPhotoGeneration
        realPhotoStatus = .loading
        do {
            let data = try await Self.transferData(from: item)
            let image = try await Self.decode(data)
            guard generation == realPhotoGeneration, !Task.isCancelled else { return }
            state.crop = ComparisonCrop()
            realPhoto = image
            photoMetadata = ComparisonImageData.metadata(from: data)
            realPhotoStatus = .loaded
        } catch {
            guard generation == realPhotoGeneration, !Task.isCancelled else { return }
            realPhotoStatus = .failed(Self.message(for: error))
        }
    }

    func replaceReference(with item: PhotosPickerItem) async {
        referenceGeneration += 1
        let generation = referenceGeneration
        referenceStatus = .loading
        do {
            let data = try await Self.transferData(from: item)
            let image = try await Self.decode(data)
            guard generation == referenceGeneration, !Task.isCancelled else { return }
            reference = image
            referenceCredit = nil
            referenceStatus = .loaded
        } catch {
            guard generation == referenceGeneration, !Task.isCancelled else { return }
            referenceStatus = .failed(Self.message(for: error))
        }
    }

    func swapOrder() {
        state.swapOrder()
    }

    private func loadSavedPhoto() async {
        guard let data = input.savedPhotoData else { return }
        realPhotoGeneration += 1
        let generation = realPhotoGeneration
        realPhotoStatus = .loading
        do {
            let image = try await Self.decode(data)
            guard generation == realPhotoGeneration, !Task.isCancelled else { return }
            state.crop = ComparisonCrop()
            realPhoto = image
            photoMetadata = ComparisonImageData.metadata(from: data)
            realPhotoStatus = .loaded
        } catch {
            guard generation == realPhotoGeneration, !Task.isCancelled else { return }
            realPhotoStatus = .failed(Self.message(for: error))
        }
    }

    private static func transferData(from item: PhotosPickerItem) async throws -> Data {
        guard let data = try await item.loadTransferable(type: Data.self) else {
            throw ComparisonImageData.Failure.unreadable
        }
        return data
    }

    private static func decode(_ data: Data) async throws -> ComparisonImage {
        let preview = try await Task.detached(priority: .userInitiated) {
            try ComparisonImageData.makePreview(from: data)
        }.value
        return ComparisonImage(data: data, preview: UIImage(cgImage: preview.image))
    }

    private static func message(for error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}
