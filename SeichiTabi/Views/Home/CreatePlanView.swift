//
//  CreatePlanView.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/7/12.
//

import SwiftUI
import SwiftData

struct CreatePlanView: View {
    
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var animeTitle = ""
    @State private var destination = ""
    @State private var note = ""
    @State private var date = Date()
    private var trimmedAnimeTitle: String {
        animeTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedDestination: String {
        destination.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSave: Bool {
        !trimmedAnimeTitle.isEmpty &&
        !trimmedDestination.isEmpty
    }
    
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Anime") {
                    TextField("Anime Title", text: $animeTitle)
                }
                Section("Destination") {
                    TextField("Destination", text: $destination)
                }
                Section("Note") {
                    TextField("Note", text: $note)
                }
                Section("Date") {
                    DatePicker("Trip Date", selection: $date, displayedComponents: .date)
                }
                Section("Next Step") {
                    Text("创建计划后，可以在计划详情页继续添加圣地地点。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section {
                    Button {
                        let plan = PilgrimagePlan(
                            animeTitle: trimmedAnimeTitle,
                            destination: trimmedDestination,
                            date: date,
                            note: note,
                            isCompleted: false
                        )
                        modelContext.insert(plan)
                        dismiss()
                    } label: {
                        Text("Save")
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                    .disabled(!canSave)
                }
            }
            .navigationTitle("New Pilgrimage")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.headline)
                    }
                    .accessibilityLabel("Close")
                }
            }
        }
    }
}
