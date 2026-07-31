//
//  OngoingView.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/6/11.
//

import SwiftUI

struct OngoingView: View {
    // Shared state that controls whether a pilgrimage is currently active.
    @State private var viewModel = OngoingViewModel()
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !viewModel.isPilgrimageStarted {
                    // State 1: Show the pre-start dashboard before the trip begins.
                    PreStartDashboard()
                } else {
                    // State 2: Show the active map and spot radar dashboard.
                    ActivePilgrimageDashboard()
                }
            }
            .navigationTitle(viewModel.isPilgrimageStarted ? "巡礼进行时" : "准备出发")
            .navigationBarTitleDisplayMode(.inline)
        }
        .environment(viewModel) // Inject the view model into child views.
    }
}

#Preview {
    OngoingView()
}
