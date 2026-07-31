//
//  ContentView.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/6/9.
//

import SwiftUI
import SwiftData

struct ContentView: View {
    enum Tab {
        case home, ongoing, history
    }
    
    @State private var selection: Tab = .home

    var body: some View {
        TabView(selection: $selection) {
            HomeView()
                .tabItem {
                    Label("Home", systemImage: "map.fill")
                }
                .tag(Tab.home)

            OngoingView()
                .tabItem {
                    Label("Ongoing", systemImage: "arcade.stick")
                }
                .tag(Tab.ongoing)
            HistoryView()
                .tabItem {
                    Label("History", systemImage: "books.vertical.fill")
                }
                .tag(Tab.history)
        }
        .tint(.blue)
    }
}

// MARK: - ContentView Preview
#Preview {
    ContentView()
        // Injecting the dummy container here provides database Wi-Fi
        // to all its children tabs (HomeView, OngoingView, HistoryView)
        .modelContainer(PreviewSampleData.container)
}
