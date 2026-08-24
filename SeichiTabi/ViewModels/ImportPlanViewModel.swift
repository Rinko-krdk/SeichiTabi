//
//  ImportPlanViewModel.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/08/19.
//

import Foundation
import Observation

@MainActor
@Observable
final class ImportPlanViewModel {
    var subjectIDText = ""
    var importedPlan: PilgrimagePlan?
    var isLoading = false
    var errorMessage: String?
    
    private let service = AnitabiAPIService()
    private let repository = PilgrimageImportRepository()
    
    func importBangumi() async {
        guard let subjectID = Int(subjectIDText) else {
            errorMessage = "Please enter a valid subject ID"
            return
        }
        
        isLoading = true
        errorMessage = nil
        
        do {
            let response = try await service.fetchBangumiLite(subjectID: subjectID)
            importedPlan = repository.makePlan(from: response)
        } catch {
            errorMessage = "Failed to fetch data: \(error.localizedDescription)"
        }
        
        isLoading = false
    }
}
