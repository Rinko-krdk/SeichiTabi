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
    
    var body: some View {
        VStack(spacing: 0) {
            // 1. Top status bar (HUD).
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(viewModel.activeAnime).font(.subheadline).bold()
                    Text("当前踩点进度：\(viewModel.completedCount)/\(viewModel.totalSpots)").font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                
                // Emergency stop or finish button.
                Button(role: .destructive) {
                    withAnimation { viewModel.endPilgrimage() }
                } label: {
                    Text("结束")
                        .font(.caption)
                        .bold()
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.red.opacity(0.1))
                        .cornerRadius(8)
                }
            }
            .padding()
            .background(Color(.systemBackground))
            
            // 2. Main map area. This placeholder can later be replaced with MapKit.
            ZStack {
                // Map placeholder.
                Rectangle()
                    .fill(Color(.systemGroupedBackground))
                
                // Placeholder for route and pin rendering.
                VStack(spacing: 12) {
                    Image(systemName: "map.fill")
                        .font(.largeTitle)
                        .foregroundColor(.secondary.opacity(0.5))
                    Text("『高德/Apple Map 路线渲染区域』")
                        .font(.footnote)
                        .foregroundColor(.secondary.opacity(0.7))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            
            // 3. Bottom card for the current shooting spot radar.
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label("下一站距离你 120 米", systemImage: "location.north.fill")
                        .font(.subheadline)
                        .bold()
                        .foregroundColor(.blue)
                    Spacer()
                    Text("顺序：第 2/5 个")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                
                HStack(spacing: 12) {
                    // Placeholder for storyboard reference image.
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color.gray.opacity(0.3))
                        .frame(width: 100, height: 70)
                        .overlay {
                            Text("分镜剧照").font(.caption2).foregroundColor(.secondary)
                        }
                    
                    VStack(alignment: .leading, spacing: 4) {
                        Text("池袋大塚站前天桥")
                            .font(.headline)
                        Text("《MyGO!!!!!》第3话祥子与灯相遇的天桥")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(2)
                    }
                    
                    Spacer()
                    
                    // Primary check-in action. This can later launch the camera.
                    Button {
                        // Trigger the current spot check-in action.
                        viewModel.checkInCurrentSpot()
                    } label: {
                        Image(systemName: "camera.fill")
                            .font(.title3)
                            .foregroundColor(.white)
                            .padding(14)
                            .background(Color.blue)
                            .clipShape(Circle())
                    }
                }
            }
            .padding(20)
            .background(Color(.systemBackground))
            // Apply top rounded corners and a subtle shadow to the bottom radar panel.
            .clipShape(RoundedCorner(radius: 24, corners: [.topLeft, .topRight]))
            .shadow(color: Color.black.opacity(0.06), radius: 10, x: 0, y: -5)
        }
    }
}
