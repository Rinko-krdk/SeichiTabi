import SwiftUI

struct VisitPhotoDetailView: View {
    let log: VisitLog
    @Environment(\.dismiss) private var dismiss
    @State private var comparisonData: Data?
    @State private var exportURL: URL?
    @State private var errorMessage: String?
    @State private var isRendering = false
    @State private var showsComparison = false
    @State private var renderID = UUID()

    private var canCompare: Bool { log.referencePhotoData != nil && log.photoData != nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if canCompare {
                        Picker("Photo display", selection: $showsComparison) {
                            Text("Visit Photo").tag(false)
                            Text("Comparison").tag(true)
                        }.pickerStyle(.segmented)
                    }
                    if let data = showsComparison ? comparisonData : log.photoData,
                       let image = UIImage(data: data) {
                        Image(uiImage: image).resizable().scaledToFit()
                            .accessibilityLabel(showsComparison ? "Reference above visit photo with visit details" : "Visit photo")
                    }
                    if isRendering { ProgressView("Creating comparison…") }
                    Text(log.spot.name).font(.title2.bold())
                    Text(log.date, format: .dateTime.year().month().day()).foregroundStyle(.secondary)
                    if canCompare {
                        if let exportURL {
                            ShareLink(item: exportURL) { Label("Share Comparison", systemImage: "square.and.arrow.up") }
                                .buttonStyle(.borderedProminent)
                        } else {
                            Button("Create Comparison", systemImage: "rectangle.split.1x2") { render() }
                                .buttonStyle(.borderedProminent).disabled(isRendering)
                        }
                    }
                }
                .padding()
                .frame(maxWidth: 800)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Visit Photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .operationError("Couldn't Create Comparison", message: $errorMessage)
            .onChange(of: showsComparison) { if showsComparison && comparisonData == nil { render() } }
            .onDisappear {
                renderID = UUID()
                if let exportURL { try? FileManager.default.removeItem(at: exportURL) }
                exportURL = nil
            }
        }
    }

    private func render() {
        guard !isRendering else { return }
        let token = UUID(); renderID = token
        isRendering = true
        let reference = log.referencePhotoData, photo = log.photoData
        let name = log.spot.name, date = log.date, work = log.sourceAnimeTitleSnapshot
        Task {
            do {
                let data = try await Task.detached(priority: .userInitiated) {
                    try VisitComparisonService.jpeg(referenceData: reference, photoData: photo,
                                                    spotName: name, date: date, workTitle: work)
                }.value
                guard renderID == token else { return }
                // Keep the rendered preview if writing fails; retry regenerates the export.
                comparisonData = data
                exportURL = try VisitComparisonService.writeTemporaryJPEG(data)
                isRendering = false
            } catch {
                guard renderID == token else { return }
                isRendering = false
                errorMessage = error.localizedDescription
            }
        }
    }
}
