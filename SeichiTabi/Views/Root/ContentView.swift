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
        case atlas, home, ongoing, history, settings
    }
    
    @State private var selection: Tab = .atlas
    @AppStorage(AppAppearance.storageKey) private var appearance: AppAppearance = .system

    var body: some View {
        TabView(selection: $selection) {
            AtlasMapView()
                .tabItem {
                    Label("Atlas", systemImage: "map")
                }
                .tag(Tab.atlas)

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
            SettingsView()
                .tabItem {
                    Label("Settings", systemImage: "gearshape.fill")
                }
                .tag(Tab.settings)
        }
        .tint(.blue)
        .preferredColorScheme(appearance.colorScheme)
    }
}

// MARK: - ContentView Preview
#Preview {
    ContentView()
        // Injecting the dummy container here provides database Wi-Fi
        // to all its children tabs
        .modelContainer(PreviewSampleData.container)
}
