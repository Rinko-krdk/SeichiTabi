//
//  HomeViewModel.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/7/7.
//

import SwiftUI

@Observable
final class HomeViewModel {
    var showCreatePlanSheet = false
    
    func openCreatePlanSheet() {
        showCreatePlanSheet = true
    }
    
    func closeCreatePlanSheet() {
        showCreatePlanSheet = false
    }
}
