//
//  ActivePilgrimageDashboard.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/7/9.
//
import SwiftUI

// Subview 2: Active pilgrimage dashboard with map and spot radar.
struct ActivePilgrimageDashboard: View {
    
    @Environment(OngoingViewModel.self) private var viewModel
    let plan: PilgrimagePlan
    
    var body: some View {
        Text("Active pilgrimage dashboard")
        
        Button {
            viewModel.isPilgrimageStarted.toggle()
        } label: {
            Text("stop pilgrimage")
        }
        
    }
}
