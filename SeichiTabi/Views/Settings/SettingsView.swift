import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct SettingsView: View {
    @AppStorage(AppAppearance.storageKey) private var appearance: AppAppearance = .system
    @AppStorage(AppPreferences.mapStyleKey) private var mapStyle: PreferredMapStyle = .standard
    @AppStorage(AppPreferences.showsVisitedKey) private var showsVisited = true
    @Environment(\.modelContext) private var modelContext
    @State private var backupDocument: BackupDocument?
    @State private var exporting = false
    @State private var importing = false
    @State private var pendingBackup: PilgrimageBackup?
    @State private var confirmRestore = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Color Scheme", selection: $appearance) {
                        ForEach(AppAppearance.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                } header: {
                    Text("Appearance")
                } footer: {
                    Text("System follows your device’s appearance. Your selection is saved automatically.")
                }
                Section {
                    Button("Export Backup", systemImage: "square.and.arrow.up") {
                        do {
                            backupDocument = BackupDocument(data: try BackupService().export(from: modelContext))
                            exporting = true
                        } catch { message = "Backup couldn't be exported.\n\(error.localizedDescription)" }
                    }
                    Button("Restore from Backup", systemImage: "square.and.arrow.down") { importing = true }
                } header: {
                    Text("Backup & Restore")
                } footer: {
                    Text("Includes plans, spots, spot photos and check-in dates. Restore adds missing plans and skips plans already on this device. App preferences stay on this device.")
                }
                Section {
                    Picker("Map Style", selection: $mapStyle) {
                        ForEach(PreferredMapStyle.allCases) { style in
                            Text(style.title).tag(style)
                        }
                    }
                    Toggle("Show Visited Spots", isOn: $showsVisited)
                } header: {
                    Text("Maps")
                } footer: {
                    Text("Visited spots can be hidden on multi-spot maps. Spot lists, progress and individual spot maps stay available.")
                }
                Section("About & Help") {
                    LabeledContent("Version", value: AppInformation.version)
                    NavigationLink("User Guide") { UserGuideView() }
                    Link(destination: AppInformation.feedbackURL) {
                        Label("Report an Issue on GitHub", systemImage: "bubble.left.and.text.bubble.right")
                    }
                    Text("Opens the SeichiTabi repository's new issue page with a feedback template. A GitHub account is required to submit.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
        }
        .fileExporter(isPresented: $exporting, document: backupDocument, contentType: .json,
                      defaultFilename: "SeichiTabi-Backup-\(Date.now.formatted(.iso8601.year().month().day().dateSeparator(.dash)))") { result in
            backupDocument = nil
            if case .failure(let error) = result { message = "Backup couldn't be exported.\n\(error.localizedDescription)" }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get()
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                pendingBackup = try BackupService().decode(Data(contentsOf: url))
                confirmRestore = true
            } catch {
                pendingBackup = nil
                message = "Backup couldn't be opened.\n\(error.localizedDescription)"
            }
        }
        .confirmationDialog("Restore Backup?", isPresented: $confirmRestore, titleVisibility: .visible, presenting: pendingBackup) { backup in
            Button("Add Missing Plans") {
                do {
                    let result = try BackupService().restore(backup, into: modelContext.container)
                    message = "Added \(result.added) plans. Skipped \(result.skipped) existing plans."
                } catch { message = "Restore failed. No backup data was added.\n\(error.localizedDescription)" }
                pendingBackup = nil
            }
            Button("Cancel", role: .cancel) { pendingBackup = nil }
        } message: { backup in
            if backup.version == 1 {
                Text("This older backup can add \(backup.plans.count) plans and \(backup.spotCount) spots. Old spot notes, camera references and visit records are excluded. Plans already on this device are skipped.")
            } else {
                Text("Backup contains \(backup.plans.count) plans, \(backup.spotCount) spots and \(backup.logCount) check-ins. Plans already on this device are skipped.")
            }
        }
        .alert("Backup & Restore", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") { message = nil }
        } message: { Text(message ?? "") }
    }
}

private struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    let data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

private enum AppInformation {
    static var version: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
        return "\(version) (\(build))"
    }

    static var feedback: String {
        """
        SeichiTabi Feedback
        App version: \(version)
        Device / iOS version:

        What happened / suggestion:

        Steps to reproduce:

        Expected result:

        Actual result:
        """
    }

    static var feedbackURL: URL {
        var components = URLComponents(string: "https://github.com/Rinko-krdk/SeichiTabi/issues/new")!
        components.queryItems = [URLQueryItem(name: "body", value: feedback)]
        return components.url!
    }
}

private struct UserGuideView: View {
    var body: some View {
        List {
            Section("Plan a Trip") {
                Text("Create a plan in Home, then add spots using an Apple Maps place link or decimal coordinates. Save each form to keep your changes.")
            }
            Section("Spot Check-in") {
                Text("In Ongoing, tap Check In to record the date and mark a spot visited. Open the spot to see its check-in dates. You can also change Visited in the spot editor independently of its records.")
            }
            Section("Ongoing & History") {
                Text("Start or resume a plan in Ongoing. Stop returns to Ready without erasing progress. Complete a plan to move it to History; you can reopen it from Plan Detail.")
            }
            Section("Back Up Your Data") {
                Text("Export a backup to Files. It includes spot photos and check-in dates. Restoring an older backup keeps the plans and spots, including their visited status, and excludes retired spot notes, camera references and visit records.")
            }
        }
        .navigationTitle("User Guide")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    SettingsView()
}
