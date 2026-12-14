import Foundation
import Testing
@testable import SeichiTabi

struct DistanceTextTests {
    private let enUS = Locale(identifier: "en_US")
    private let deDE = Locale(identifier: "de_DE")

    @Test func metresBelowOneKilometreUseWholeMetres() {
        #expect(DistanceText.format(0, locale: enUS) == "0 m")
        #expect(DistanceText.format(32, locale: enUS) == "32 m")
        #expect(DistanceText.format(100, locale: enUS) == "100 m")
        #expect(DistanceText.format(850, locale: enUS) == "850 m")
        #expect(DistanceText.format(999, locale: enUS) == "999 m")
    }

    @Test func kilometresAtOneKilometreOrMoreUseOneDecimalMaximum() {
        #expect(DistanceText.format(1_000, locale: enUS) == "1 km")
        #expect(DistanceText.format(1_250, locale: enUS) == "1.3 km")
        #expect(DistanceText.format(12_500, locale: enUS) == "12.5 km")
        #expect(DistanceText.format(1_538_650, locale: enUS) == "1,538.7 km")
    }

    @Test func usesLocaleGroupingAndDecimalSeparators() {
        #expect(DistanceText.format(12_500, locale: deDE) == "12,5 km")
        #expect(DistanceText.format(1_538_650, locale: deDE) == "1.538,7 km")
    }

    @Test func invalidOrMissingDistanceRendersPlaceholder() {
        #expect(DistanceText.format(.nan, locale: enUS) == "—")
        #expect(DistanceText.format(.infinity, locale: enUS) == "—")
        #expect(DistanceText.format(-1, locale: enUS) == "—")
    }
}
