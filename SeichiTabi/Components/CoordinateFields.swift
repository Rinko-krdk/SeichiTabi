import SwiftUI

struct CoordinateFields: View {
    @Binding var latitude: String
    @Binding var longitude: String

    var body: some View {
        Section {
            TextField("Latitude", text: $latitude)
                .keyboardType(.numbersAndPunctuation)
            if let error = error(for: latitude, range: -90...90, label: "Latitude") {
                Text(error).font(.caption).foregroundStyle(.red)
            }
            TextField("Longitude", text: $longitude)
                .keyboardType(.numbersAndPunctuation)
            if let error = error(for: longitude, range: -180...180, label: "Longitude") {
                Text(error).font(.caption).foregroundStyle(.red)
            }
        } header: {
            Text("Coordinates")
        } footer: {
            Text("Latitude: −90 to 90. Longitude: −180 to 180. Negative values are supported.")
        }
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
    }

    private func error(for text: String, range: ClosedRange<Double>, label: String) -> String? {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "\(label) is required." }
        guard let value = SpotCoordinate.parse(text) else { return "Enter a decimal number for \(label.lowercased())." }
        return range.contains(value) ? nil : "\(label) must be between \(Int(range.lowerBound)) and \(Int(range.upperBound))."
    }
}
