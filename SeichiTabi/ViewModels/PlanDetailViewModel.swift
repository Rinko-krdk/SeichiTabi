//
//  PlanDetailViewModel.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/7/13.
//

import SwiftUI

@Observable
final class PlanDetailViewModel {
    var showAddSpotSheet = false
    var editingSpot: PilgrimageSpot?
    
    func openAddSpot() {
        editingSpot = nil
        showAddSpotSheet = true
    }

    func openEditSpot(_ spot: PilgrimageSpot) {
        editingSpot = spot
        showAddSpotSheet = true
    }

    func closeSpotEditor() {
        editingSpot = nil
        showAddSpotSheet = false
    }

//    func sortedSpots(from plan: PilgrimagePlan) -> [PilgrimageSpot] {
//        plan.spots.sorted { lhs, rhs in
//            lhs.orderIndex < rhs.orderIndex
//        }
//    }
}
