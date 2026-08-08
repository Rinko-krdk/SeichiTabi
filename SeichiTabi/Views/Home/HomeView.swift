//
//  HomeView.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/6/10.
//

import SwiftUI
import SwiftData

struct HomeView: View {
    
    @Query(filter: #Predicate<PilgrimagePlan> { !$0.isCompleted }, sort: \PilgrimagePlan.date)
    private var pendingPlans: [PilgrimagePlan]
    @State private var viewModel = HomeViewModel()
    @Environment(\.modelContext) private var modelContext
    @State private var selectedPlan: PilgrimagePlan?

    private func deletePlan(_ plan: PilgrimagePlan) {
        modelContext.delete(plan)
    }
    
    private var createPlanCard: some View {
        RoundedRectangle(cornerRadius: 24)
            .fill(.secondary.opacity(0.15))
            .frame(height: 220)
            .overlay {
                VStack(spacing: 10) {
                    Image(systemName: "safari.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(.blue.opacity(0.8))
                    Text("Tap to plan a new pilgrimage")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .onTapGesture {
                viewModel.openCreatePlanSheet()
            }
    }
    
    var body: some View {
        
        // NavigationStack
        NavigationStack {
            List {
                Section {
                    createPlanCard
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                }
                
                Section("Recent Pilgrimage Log") {
                    if pendingPlans.isEmpty {
                        ContentUnavailableView(
                            "暂无出行计划",
                            systemImage: "paperplane",
                            description: Text("先创建一个巡礼计划，再添加圣地地点")
                        )
                        .listRowSeparator(.hidden)
                    } else {
                        ForEach(pendingPlans) { plan in
                            UnifiedPlanCard(plan: plan)
                                .frame(maxWidth: .infinity)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    selectedPlan = plan
                                }
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    Button(role: .destructive) {
                                        deletePlan(plan)
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                        }
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                    }
                }
            }
            .navigationDestination(item: $selectedPlan) { plan in
                PlanDetailView(plan: plan)
            }
            .listStyle(.plain)
            .navigationTitle("SeichiTabi") // App name
            .toolbar {
                // Camera button
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        print("点击了打卡相机！")
                    } label: {
                        Image(systemName: "camera.viewfinder")
                            .font(.title2)
                            .bold()
                    }
                }
            }
        }
        .sheet(isPresented: $viewModel.showCreatePlanSheet) {
            CreatePlanView()
        }
    }
}


#Preview {
    HomeView()
        // Inject the memory dummy database into the canvas preview env
        .modelContainer(PreviewSampleData.container)
}

