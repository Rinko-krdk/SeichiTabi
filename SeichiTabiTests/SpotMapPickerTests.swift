import Foundation
import MapKit
import Testing
@testable import SeichiTabi

@MainActor
private final class MapStub: MapLocationProviding {
    var reverse: (SpotCoordinate) async throws -> [String] = { _ in [] }
    var find: (String) async throws -> [MapPlace] = { _ in [] }
    var requested: [SpotCoordinate] = []
    var cancellations = 0
    func search(_ query: String, region: MKCoordinateRegion?) async throws -> [MapPlace] { try await find(query) }
    func addresses(at coordinate: SpotCoordinate) async throws -> [String] { requested.append(coordinate); return try await reverse(coordinate) }
    func cancelSearch() {}
    func cancelAddresses() { cancellations += 1 }
}

@MainActor
struct SpotMapPickerTests {
    let point = SpotCoordinate(latitude: 35, longitude: 139)

    @Test func noPlacemarkIsEmptyButOtherFailuresRemainErrors() {
        #expect(MapLocationService.isNoResult(NSError(domain: MKErrorDomain, code: 4)))
        #expect(!MapLocationService.isNoResult(NSError(domain: MKErrorDomain, code: 2)))
        #expect(!MapLocationService.isNoResult(NSError(domain: MKErrorDomain, code: 3)))
        #expect(!MapLocationService.isNoResult(NSError(domain: NSURLErrorDomain, code: 4)))
        #expect(!MapLocationService.isNoResult(URLError(.notConnectedToInternet)))
    }

    @Test func candidatesRequireChoiceAndNeverMoveCoordinate() async {
        let service = MapStub()
        service.reverse = { _ in [" A ", "", "A", "B"] }
        let model = SpotMapPickerViewModel(service: service)
        model.selectCoordinate(point)
        await model.addressTask?.value
        #expect(model.addressCandidates == ["A", "B"] && model.selection?.address == nil)
        model.chooseAddress("B")
        #expect(model.selection?.address == "B" && model.selection?.coordinate == point)
        model.chooseAddress(nil)
        #expect(model.selection?.address == nil)
        model.selectCoordinate(SpotCoordinate(latitude: .nan, longitude: 0))
        #expect(service.requested.count == 1 && model.selection?.coordinate == point)
    }

    @Test func lateAddressAndCancelledResponseCannotRestoreOldAddress() async throws {
        let service = MapStub()
        var pending: [CheckedContinuation<[String], Error>] = []
        service.reverse = { _ in try await withCheckedThrowingContinuation { pending.append($0) } }
        let model = SpotMapPickerViewModel(service: service)
        model.selectCoordinate(point)
        let firstTask = model.addressTask
        while pending.count < 1 { await Task.yield() }
        model.selectCoordinate(SpotCoordinate(latitude: 36, longitude: 140))
        while pending.count < 2 { await Task.yield() }
        pending[1].resume(returning: ["New"])
        await model.addressTask?.value
        model.chooseAddress("New")
        pending[0].resume(returning: ["Old"])
        await firstTask?.value
        #expect(model.addressCandidates == ["New"] && model.selection?.address == "New")
        model.resolveAddress()
        let cancelled = model.addressTask
        while pending.count < 3 { await Task.yield() }
        model.cancel()
        pending[2].resume(returning: ["Cancelled"])
        await cancelled?.value
        #expect(model.addressCandidates.isEmpty && !model.isResolvingAddress)
    }

    @Test func failureAndEmptyAddressesAllowRetryAndCoordinateSelection() async {
        let service = MapStub()
        service.reverse = { _ in throw URLError(.notConnectedToInternet) }
        let model = SpotMapPickerViewModel(service: service)
        model.selectCoordinate(point)
        await model.addressTask?.value
        #expect(model.addressError != nil && model.selection?.coordinate == point)
        service.reverse = { _ in [] }
        model.resolveAddress()
        await model.addressTask?.value
        #expect(model.addressError == nil && model.addressCandidates.isEmpty)
        service.reverse = { _ in ["Address"] }
        model.resolveAddress()
        await model.addressTask?.value
        #expect(model.addressCandidates == ["Address"] && model.selection?.address == nil)
    }

    @Test func searchDistinguishesEmptyFailureAndStaleResponse() async {
        let service = MapStub()
        let model = SpotMapPickerViewModel(service: service)
        model.query = "Place"
        await model.search(region: nil)
        #expect(model.searched && model.results.isEmpty && model.searchError == nil)
        service.find = { _ in throw URLError(.notConnectedToInternet) }
        await model.search(region: nil)
        #expect(!model.searched && model.searchError != nil && model.query == "Place")
        var pending: CheckedContinuation<[MapPlace], Error>?
        service.find = { _ in try await withCheckedThrowingContinuation { pending = $0 } }
        let task = Task { await model.search(region: nil) }
        while pending == nil { await Task.yield() }
        model.query = "New"
        pending?.resume(returning: [MapPlace(coordinate: point, name: "Old", address: "Old")])
        await task.value
        #expect(model.results.isEmpty && !model.isSearching && model.searchError == nil)
    }

    @Test func resultAddressResetsWhenPointMovesAndDraftRulesPreserveManualText() async {
        let model = SpotMapPickerViewModel(service: MapStub())
        model.selectPlace(MapPlace(coordinate: point, name: "Place", address: "Address"))
        #expect(model.selection?.address == "Address")
        model.selectCoordinate(point)
        #expect(model.selection?.address == nil && model.addressCandidates.isEmpty)
        await model.addressTask?.value
        #expect(MapAddressDraft.applying("New", current: "Typed", previousSuggestion: "Old") == "New")
        #expect(MapAddressDraft.applying(nil, current: "Old", previousSuggestion: "Old") == "")
        #expect(MapAddressDraft.applying(nil, current: "Typed", previousSuggestion: "Old") == "Typed")
    }
}
