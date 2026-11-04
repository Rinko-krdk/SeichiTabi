import Foundation
import Observation

@MainActor
@Observable
final class ImportPlanViewModel {
    var subjectIDText = "" {
        didSet { if subjectIDText != oldValue { cancelImport() } }
    }
    private(set) var importedPlan: PilgrimagePlan?
    private(set) var skippedSpotCount = 0
    private(set) var duplicateSpotCount = 0
    private(set) var selectedSources = Set<AnitabiSourceKey>()
    private(set) var isLoading = false
    private(set) var errorMessage: String?

    private let fetch: (Int) async throws -> AnitabiBangumiResponse
    private let repository = PilgrimageImportRepository()
    private var requestID = UUID()

    init(fetch: @escaping (Int) async throws -> AnitabiBangumiResponse = {
        try await AnitabiAPIService().fetchBangumiLite(subjectID: $0)
    }) { self.fetch = fetch }

    func cancelImport() {
        requestID = UUID()
        isLoading = false
        importedPlan = nil
        skippedSpotCount = 0
        duplicateSpotCount = 0
        selectedSources = []
        errorMessage = nil
    }

    func selectedSpots(excluding existing: Set<AnitabiSourceKey> = []) -> [PilgrimageSpot] {
        (importedPlan?.spots ?? []).filter {
            guard let key = $0.anitabiSourceKey else { return false }
            return selectedSources.contains(key) && !existing.contains(key)
        }
    }

    func selectAll(excluding existing: Set<AnitabiSourceKey> = []) {
        selectedSources = Set((importedPlan?.spots ?? []).compactMap(\.anitabiSourceKey)).subtracting(existing)
    }

    func clearSelection() { selectedSources = [] }

    func toggle(_ key: AnitabiSourceKey, excluding existing: Set<AnitabiSourceKey> = []) {
        guard !existing.contains(key),
              importedPlan?.spots.contains(where: { $0.anitabiSourceKey == key }) == true else { return }
        if selectedSources.contains(key) { selectedSources.remove(key) }
        else { selectedSources.insert(key) }
    }

    func importBangumi(excluding existing: Set<AnitabiSourceKey> = []) async {
        guard !isLoading else { return }
        cancelImport()
        guard let subjectID = Int(subjectIDText), subjectID > 0 else {
            errorMessage = "Please enter a valid subject ID"
            return
        }
        let currentRequest = requestID
        isLoading = true
        defer { if requestID == currentRequest { isLoading = false } }
        do {
            let response = try await fetch(subjectID)
            guard requestID == currentRequest else { return }
            try Task.checkCancellation()
            let result = try repository.makePlan(from: response)
            importedPlan = result.plan
            skippedSpotCount = result.skippedSpotCount
            duplicateSpotCount = result.duplicateSpotCount
            selectAll(excluding: existing)
        } catch {
            guard requestID == currentRequest else { return }
            if error is CancellationError { return }
            errorMessage = "Failed to fetch data: \(error.localizedDescription)"
        }
    }
}
