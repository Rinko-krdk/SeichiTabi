//
//  OngoingView.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/6/11.
//

import SwiftUI

struct OngoingView: View {
    // 💡 核心控制状态：是否已经开启巡礼
    @State private var isPilgrimageStarted: Bool = false
    
    // 假数据：当前正在进行的计划信息
    let activeAnime = "BanG Dream! MyGO!!!!!"
    let totalSpots = 5
    @State private var completedCount = 1
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !isPilgrimageStarted {
                    // ─── 状态一：未开始，展示出征整备界面 ───
                    PreStartDashboard(isStarted: $isPilgrimageStarted, animeTitle: activeAnime)
                } else {
                    // ─── 状态二：行动中，进入硬核大地图与机位雷达 ───
                    ActivePilgrimageDashboard(
                        animeTitle: activeAnime,
                        completedCount: $completedCount,
                        totalSpots: totalSpots,
                        isStarted: $isPilgrimageStarted
                    )
                }
            }
            .navigationTitle(isPilgrimageStarted ? "巡礼进行时" : "准备出发")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

// ── 🧩 子组件 1：出征整备界面 ──
struct PreStartDashboard: View {
    @Binding var isStarted: Bool
    let animeTitle: String
    
    var body: some View {
        VStack(spacing: 30) {
            Spacer()
            
            // 选中的计划卡片
            VStack(spacing: 12) {
                Image(systemName: "compass.drawing")
                    .font(.system(size: 60))
                    .foregroundColor(.blue)
                
                Text("当前准备执行的计划")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                Text(animeTitle)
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
            
            // 具有极强仪式感的“开始巡礼”发射按钮
            Button {
                withAnimation(.spring()) {
                    isStarted = true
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

// ── 🧩 子组件 2：高能行动中面板（地图+雷达） ──
struct ActivePilgrimageDashboard: View {
    let animeTitle: String
    @Binding var completedCount: Int
    let totalSpots: Int
    @Binding var isStarted: Bool
    
    var body: some View {
        VStack(spacing: 0) {
            // 1. 顶部的顶通状态栏 (HUD)
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(animeTitle).font(.subheadline).bold()
                    Text("当前踩点进度：\(completedCount)/\(totalSpots)").font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                
                // 紧急中止/完成巡礼按钮
                Button(role: .destructive) {
                    withAnimation { isStarted = false }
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
            
            // 2. 中间大地图区域（这里后面接入 MapKit，先用精美占位模拟路线规划）
            ZStack {
                // 地图占位
                Rectangle()
                    .fill(Color(.systemGroupedBackground))
                
                // 模拟系统规划的路径和 Pin 针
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
            
            // 3. 底部的“当前机位雷达卡片”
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
                    // 模拟分镜剧照预览图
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
                    
                    // 核心动作按钮：直接唤醒相机去打破第四面墙！
                    Button {
                        // 触发相机打卡动作
                        if completedCount < totalSpots { completedCount += 1 }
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
            // 给底部的雷达舱加上优雅的上圆角阴影
            .clipShape(RoundedCorner(radius: 24, corners: [.topLeft, .topRight]))
            .shadow(color: Color.black.opacity(0.06), radius: 10, x: 0, y: -5)
        }
    }
}

// 📐 辅助工具：方便 SwiftUI 局部切圆角的 Shape
struct RoundedCorner: Shape {
    var radius: CGFloat = .infinity
    var corners: UIRectCorner = .allCorners

    func path(in rect: CGRect) -> Path {
        let path = UIBezierPath(roundedRect: rect, byRoundingCorners: corners, cornerRadii: CGSize(width: radius, height: radius))
        return Path(path.cgPath)
    }
}

#Preview {
    OngoingView()
}
