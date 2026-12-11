import Foundation
import Testing
@testable import SeichiTabi

@MainActor
struct CoordinateImportTests {
    @Test func parsingRequiresCompleteFiniteDecimalInput() {
        let en = Locale(identifier: "en_US")
        let de = Locale(identifier: "de_DE")
        for value in ["", " ", "1x", "1 2", "1,000", "1.2.3", "NaN", "Infinity", "1e2", "12\n34"] {
            #expect(SpotCoordinate.parse(value, locale: en) == nil)
        }
        #expect(SpotCoordinate.parse(" -35.75 ", locale: en) == -35.75)
        #expect(SpotCoordinate.parse("-35,75", locale: de) == -35.75)
        #expect(SpotCoordinate.parse("-35.75", locale: de) == -35.75)
        #expect(SpotCoordinate.parse("1.234,56", locale: de) == nil)
        #expect(SpotCoordinate.from(latitude: "0", longitude: "0", locale: en) == SpotCoordinate(latitude: 0, longitude: 0))
        #expect(SpotCoordinate.from(latitude: "91", longitude: "0", locale: en) == nil)
    }

    @Test func storedDecimalDraftsPreserveSmallAndBoundaryValues() {
        for value in [0.0, -0.0, 35.7295, -90, 180, 1e-20, -1e-7, Double.leastNonzeroMagnitude] {
            #expect(SpotCoordinate.parse(SpotCoordinate.text(for: value), locale: Locale(identifier: "en_US")) == value)
        }
    }

    @Test func boundariesAndNonfiniteCoordinates() {
        for lat in [-90.0, 0, 90] {
            for lon in [-180.0, 0, 180] { #expect(SpotCoordinate(latitude: lat, longitude: lon).isValid) }
        }
        for lat in [-90.001, 90.001, .nan, .infinity, -.infinity] {
            #expect(!SpotCoordinate(latitude: lat, longitude: 0).isValid)
        }
        for lon in [-180.001, 180.001, .nan, .infinity, -.infinity] {
            #expect(!SpotCoordinate(latitude: 0, longitude: lon).isValid)
        }
    }
}
