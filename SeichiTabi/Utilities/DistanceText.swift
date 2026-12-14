import Foundation

/// Formats user-facing distances with the current locale.
///
/// Below 1 km: whole metres with no decimals ("850 m"). At or above 1 km:
/// kilometres with at most one decimal and trailing zeros removed ("1 km",
/// "1.3 km"), including the locale's grouping separator ("1,538.7 km").
/// Invalid values render a placeholder. Callers must keep using the raw
/// distance for business rules such as the 100 m check-in radius.
nonisolated enum DistanceText {
    static func format(_ meters: Double, locale: Locale = .autoupdatingCurrent) -> String {
        guard meters.isFinite, meters >= 0 else { return "—" }
        if meters < 1_000 {
            let rounded = meters.rounded(.toNearestOrAwayFromZero)
            return Measurement(value: rounded, unit: UnitLength.meters)
                .formatted(.measurement(
                    width: .abbreviated,
                    usage: .asProvided,
                    numberFormatStyle: .number.precision(.fractionLength(0))
                ).locale(locale))
        }
        // Foundation rounds half-to-even; pre-round half-up so 1.25 km renders
        // as "1.3 km" and 1538.65 km as "1,538.7 km" as specified.
        let rounded = ((meters / 1_000) * 10).rounded(.toNearestOrAwayFromZero) / 10
        return Measurement(value: rounded, unit: UnitLength.kilometers)
            .formatted(.measurement(
                width: .abbreviated,
                usage: .asProvided,
                numberFormatStyle: .number.precision(.fractionLength(0...1))
            ).locale(locale))
    }
}
