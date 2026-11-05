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
                    Text("Includes plans, spots, visit logs, photos and camera references. Restore adds missing plans; a plan with an existing ID is skipped in full, including any missing spots or records. Existing data is never replaced. App preferences are not included. Backup files contain your personal data and photos; choose where to store or share them.")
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
            Text("Backup contains \(backup.plans.count) plans, \(backup.spotCount) spots and \(backup.logCount) visit logs. Existing plan IDs will be skipped in full; current data won't be overwritten.")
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
            Section("Camera & Visit Logs") {
                Text("Save a Camera Reference in an unvisited spot's editor. In Add Visit Log, view the reference, then open the iPhone Camera from Control Center or the Home Screen. Return here and choose your photo from the library to compare and save. Saving the log marks the spot visited; further visits do not increase spot progress.")
                Text("Visited spots hide Photo and Camera Reference editing. Turn off Visited to edit them; hiding them doesn't delete saved images. Existing visit logs retain their own reference snapshots.")
                Text("Tap a saved visit photo to view or share a comparison when a reference snapshot is available. Camera access can be managed in the device's Settings app.")
            }
            Section("Ongoing & History") {
                Text("Start or resume a plan in Ongoing. Stop returns to Ready without erasing progress. Complete a plan to move it to History; you can reopen it from Plan Detail.")
            }
            Section("Back Up Your Data") {
                Text("Export a backup to Files and keep it somewhere safe. It includes saved photos and reference snapshots, so files can be large. Restore adds only plans whose IDs aren't already present. It doesn't merge missing records into an existing plan or revert changes. Appearance, camera and map preferences aren't included.")
            }
        }
        .navigationTitle("User Guide")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    SettingsView()
}
