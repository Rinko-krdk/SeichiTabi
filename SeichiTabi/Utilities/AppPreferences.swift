import SwiftUI
import MapKit

enum AppPreferences {
    static let referenceOpacityKey = "cameraReferenceOpacity"
    static let showsReferenceKey = "cameraShowsReference"
    static let mapStyleKey = "preferredMapStyle"
    static let showsVisitedKey = "mapShowsVisitedSpots"
}

enum PreferredMapStyle: String, CaseIterable, Identifiable {
    case standard, satellite
    var id: String { rawValue }
    var title: String { self == .standard ? "Standard" : "Satellite" }
    var mapStyle: MapStyle { self == .standard ? .standard : .imagery }
}
