import Foundation

nonisolated struct SpatialWalkingPreference: Codable, Equatable, Sendable {
    var minutes = 30
    var maximumLeg = 15
    var strict = false

    var isValid: Bool { (5...180).contains(minutes) && (5...180).contains(maximumLeg) }
}

nonisolated struct SpatialRouteArrangement: Codable, Equatable, Sendable {
    struct Group: Codable, Equatable, Identifiable, Sendable {
        var id = UUID()
        var spotIDs: [UUID]
        var locked = false
    }

    var version = 1
    var preference = SpatialWalkingPreference()
    var groups: [Group] = []

    var spotIDs: [UUID] { groups.flatMap(\.spotIDs) }
    var isValid: Bool {
        version == 1 && preference.isValid && groups.allSatisfy { !$0.spotIDs.isEmpty }
            && Set(groups.map(\.id)).count == groups.count && Set(spotIDs).count == spotIDs.count
    }

    mutating func remove(_ id: UUID) {
        for index in groups.indices { groups[index].spotIDs.removeAll { $0 == id } }
        groups.removeAll { $0.spotIDs.isEmpty }
    }
}
