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
        errorMessage = nil
    }

    func importBangumi() async {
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
        } catch {
            guard requestID == currentRequest else { return }
            if error is CancellationError { return }
            errorMessage = "Failed to fetch data: \(error.localizedDescription)"
        }
    }
}
