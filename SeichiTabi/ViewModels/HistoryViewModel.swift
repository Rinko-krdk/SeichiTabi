//
//  HistoryViewModel.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/7/7.
//

import SwiftUI

@Observable
final class HistoryViewModel {
    var searchText = ""
    
    // MARK: - Computed Properties
    // Dynamically filter database results using the search text
    func filteredPlans(from plans: [PilgrimagePlan]) -> [PilgrimagePlan] {
        guard !searchText.isEmpty else { return plans }

        return plans.filter {
            $0.animeTitle.localizedCaseInsensitiveContains(searchText) ||
            $0.destination.localizedCaseInsensitiveContains(searchText)
        }
    }

    func totalSpotsVisited(from plans: [PilgrimagePlan]) -> Int {
        var visitedCount = 0
        for plan in plans {
            if plan.isCompleted {
                for spot in plan.spots {
                    if spot.isVisited {
                        visitedCount += 1
                    }
                }
            }
        }
        return visitedCount
    }
}
