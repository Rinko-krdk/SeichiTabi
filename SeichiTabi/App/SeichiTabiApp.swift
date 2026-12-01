//
//  SeichiTabiApp.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/6/9.
//

import SwiftUI
import SwiftData

@main
struct SeichiTabiApp: App {
    @State private var container: ModelContainer?
    @State private var loadError: String?

    var body: some Scene {
        WindowGroup {
            Group {
                if let container {
                    ContentView().modelContainer(container)
                } else if let loadError {
                    ContentUnavailableView {
                        Label("Couldn't Open Your Plans", systemImage: "externaldrive.badge.exclamationmark")
                    } description: {
                        Text(loadError)
                    } actions: {
                        Button("Retry", action: openStore)
                    }
                } else {
                    ProgressView("Opening Plans…")
                }
            }
            .task {
                if container == nil && loadError == nil { openStore() }
            }
        }
    }

    private func openStore() {
        do {
            container = try PilgrimageStore.open()
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
    }
}

