import Foundation
import Observation
import MapKit

struct MapSpotSelection {
    var coordinate: SpotCoordinate
    var name: String?
    var address: String?
}

// Explicit address choices replace a draft; declining a suggestion only removes
// a previously generated value, preserving anything the user typed themselves.
struct MapAddressDraft {
    static func applying(_ selected: String?, current: String, previousSuggestion: String?) -> String {
        if let selected { return selected }
        return current == previousSuggestion ? "" : current
    }
}

@MainActor
@Observable
final class SpotMapPickerViewModel {
    var query = "" { didSet { if query != oldValue { invalidateSearch() } } }
    private(set) var selection: MapSpotSelection?
    private(set) var results: [MapPlace] = []
    private(set) var searched = false
    private(set) var isSearching = false
    private(set) var searchError: String?
    private(set) var addressCandidates: [String] = []
    private(set) var isResolvingAddress = false
    private(set) var addressError: String?
    private(set) var addressTask: Task<Void, Never>?
    private var searchID = UUID()
    private var addressID = UUID()
    private let service: any MapLocationProviding

    init(service: (any MapLocationProviding)? = nil) { self.service = service ?? MapLocationService() }

    func search(region: MKCoordinateRegion?) async {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSearching else { return }
        let token = UUID(); searchID = token
        isSearching = true; searchError = nil; searched = false; results = []
        defer { if searchID == token { isSearching = false } }
        do {
            let places = try await service.search(text, region: region)
            guard searchID == token, !Task.isCancelled else { return }
            results = places.filter { $0.coordinate.isValid }
            searched = true
        } catch {
            guard searchID == token, !Task.isCancelled else { return }
            searchError = "Search failed. Try again or choose a point on the map."
        }
    }

    func selectPlace(_ place: MapPlace) {
        guard place.coordinate.isValid else { return }
        cancelAddressLookup()
        let address = place.address?.trimmingCharacters(in: .whitespacesAndNewlines)
        selection = MapSpotSelection(coordinate: place.coordinate, name: place.name,
                                     address: address?.isEmpty == false ? address : nil)
        addressCandidates = selection?.address.map { [$0] } ?? []
        results = []; searched = false
        if addressCandidates.isEmpty { resolveAddress() }
    }

    func selectCoordinate(_ coordinate: SpotCoordinate) {
        guard coordinate.isValid else { return }
        cancelAddressLookup()
        selection = MapSpotSelection(coordinate: coordinate, name: selection?.name, address: nil)
        resolveAddress()
    }

    func chooseAddress(_ address: String?) {
        guard address == nil || addressCandidates.contains(address!) else { return }
        selection?.address = address
    }

    func resolveAddress() {
        guard let coordinate = selection?.coordinate, coordinate.isValid else { return }
        cancelAddressLookup()
        selection?.address = nil
        let token = addressID
        isResolvingAddress = true
        addressTask = Task {
            defer { if addressID == token { isResolvingAddress = false } }
            do {
                let addresses = try await service.addresses(at: coordinate)
                guard addressID == token, !Task.isCancelled else { return }
                var seen = Set<String>()
                addressCandidates = addresses.compactMap {
                    let text = $0.trimmingCharacters(in: .whitespacesAndNewlines)
                    return !text.isEmpty && seen.insert(text).inserted ? text : nil
                }
            } catch {
                guard addressID == token, !Task.isCancelled else { return }
                addressError = "Address lookup failed. Retry or enter an address later."
            }
        }
    }

    func cancel() { invalidateSearch(); cancelAddressLookup() }

    private func invalidateSearch() {
        searchID = UUID(); service.cancelSearch()
        isSearching = false; results = []; searched = false; searchError = nil
    }

    private func cancelAddressLookup() {
        addressID = UUID(); addressTask?.cancel(); addressTask = nil; service.cancelAddresses()
        addressCandidates = []; addressError = nil; isResolvingAddress = false
    }
}
