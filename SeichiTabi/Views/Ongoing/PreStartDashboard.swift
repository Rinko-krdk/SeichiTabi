//
//  PreStartDashboard.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/7/9.
//
import SwiftUI

// Subview 1: Pre-start preparation dashboard.
struct PreStartDashboard: View {
    @Environment(OngoingViewModel.self) private var viewModel
    
    var body: some View {
        VStack(spacing: 30) {
            Spacer()
            
            // Selected pilgrimage plan card.
            VStack(spacing: 12) {
                Image(systemName: "compass.drawing")
                    .font(.system(size: 60))
                    .foregroundColor(.blue)
                
                Text("当前准备执行的计划")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                Text(viewModel.activeAnime)
                    .font(.title2)
                    .bold()
                
                Text("🗺️ 东京 · 丰岛区线路 (共 5 个机位)")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
            .padding(25)
            .background(Color(.secondarySystemBackground))
            .cornerRadius(24)
            .padding(.horizontal)
            
            Spacer()
            
            // Primary action button for starting the pilgrimage.
            Button {
                withAnimation(.spring()) {
                    viewModel.startPilgrimage()
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "play.fill")
                    Text("开始巡礼 (Start)")
                        .bold()
                }
                .font(.headline)
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .background(LinearGradient(colors: [.blue, .green], startPoint: .leading, endPoint: .trailing))
                .cornerRadius(28)
                .shadow(color: Color.blue.opacity(0.3), radius: 10, x: 0, y: 5)
            }
            .padding(.horizontal, 30)
            .padding(.bottom, 40)
        }
    }
}
