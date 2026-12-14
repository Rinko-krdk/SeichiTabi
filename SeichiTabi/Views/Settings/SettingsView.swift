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
    @State private var pendingBackup: SeichiTabiBackup?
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
                    Text("Includes guides, places, place photos and check-in dates. Restore adds missing guides and skips guides already on this device. App preferences stay on this device.")
                }
                Section {
                    Picker("Map Style", selection: $mapStyle) {
                        ForEach(PreferredMapStyle.allCases) { style in
                            Text(style.title).tag(style)
                        }
                    }
                    Toggle("Show Visited Places", isOn: $showsVisited)
                } header: {
                    Text("Maps")
                } footer: {
                    Text("Visited places can be hidden on multi-place maps. Place lists and individual place maps stay available.")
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
            Button("Add Missing Guides") {
                do {
                    let result = try BackupService().restore(backup, into: modelContext.container)
                    message = "Added \(result.addedGuides) guides and \(result.addedPlaces) places. Skipped \(result.skippedGuides) existing guides."
                } catch { message = "Restore failed. No backup data was added.\n\(error.localizedDescription)" }
                pendingBackup = nil
            }
            Button("Cancel", role: .cancel) { pendingBackup = nil }
        } message: { backup in
            Text("Backup contains \(backup.guides.count) guides, \(backup.placeCount) places and \(backup.visitCount) visits. Existing guides are skipped; places and visits are merged by identity.")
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
        var components = URLComponents(string: "\(AppProject.repositoryURL)/issues/new")!
        components.queryItems = [URLQueryItem(name: "body", value: feedback)]
        return components.url!
    }
}

private struct UserGuideView: View {
    var body: some View {
        List {
            Section("Explore") {
                Text("Atlas opens on the pilgrimage map. Browse all works in Anime, then open a work to see its places or show them on the map.")
            }
            Section("Collection") {
                Text("Favorites, visited places, guides and custom places live in Collection. Create a guide, then add places from Atlas/Anime, manually or from an Apple Maps link.")
            }
            Section("Check-ins") {
                Text("Open a place and add a visit date, including a past date. Deleting the last visit returns the place to not visited.")
            }
            Section("Back Up Your Data") {
                Text("Export a backup to Files. It includes guides, saved places, guide order, notes, favorites, photos and visit dates.")
            }
        }
        .navigationTitle("User Guide")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    SettingsView()
}
