//
//  ContentView.swift
//  SeichiTabi
//
//  Created by Rinko on 2026/6/9.
//

import SwiftUI
import SwiftData

struct ContentView: View {
    enum Tab {
        case atlas, anime, collection, settings
    }

    @State private var selection: Tab = .atlas
    @State private var atlas = AtlasViewModel()
    @State private var requestedWorkID: Int?
    @AppStorage(AppAppearance.storageKey) private var appearance: AppAppearance = .system

    var body: some View {
        TabView(selection: $selection) {
            AtlasMapView(model: atlas, requestedWorkID: $requestedWorkID)
                .tabItem {
                    Label("Atlas", systemImage: "map")
                }
                .tag(Tab.atlas)

            AnimeView(model: atlas) { work in
                requestedWorkID = work.id
                selection = .atlas
            }
            .tabItem {
                Label("Anime", systemImage: "books.vertical")
            }
            .tag(Tab.anime)

            CollectionView()
                .tabItem {
                    Label("Collection", systemImage: "bookmark")
                }
                .tag(Tab.collection)

            SettingsView()
                .tabItem {
                    Label("Settings", systemImage: "gearshape")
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
        .modelContainer(PreviewSampleData.container)
}
