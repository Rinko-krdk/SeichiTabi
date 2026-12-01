import Foundation

nonisolated struct SpotCoordinate: Hashable, Sendable {
    let latitude: Double
    let longitude: Double

    var isValid: Bool {
        latitude.isFinite && longitude.isFinite
            && (-90...90).contains(latitude) && (-180...180).contains(longitude)
    }

    // Preserve small valid stored values without scientific notation in decimal-only fields.
    static func text(for value: Double) -> String {
        let text = String(value)
        let parts = text.lowercased().split(separator: "e")
        guard parts.count == 2, let exponent = Int(parts[1]) else { return text }
        let sign = parts[0].hasPrefix("-") ? "-" : ""
        let mantissa = parts[0].trimmingCharacters(in: CharacterSet(charactersIn: "-+"))
        let components = mantissa.split(separator: ".")
        let digits = components.joined()
        let decimalIndex = components[0].count + exponent
        if decimalIndex <= 0 {
            return sign + "0." + String(repeating: "0", count: -decimalIndex) + digits
        }
        if decimalIndex >= digits.count {
            return sign + digits + String(repeating: "0", count: decimalIndex - digits.count)
        }
        let index = digits.index(digits.startIndex, offsetBy: decimalIndex)
        return sign + digits[..<index] + "." + digits[index...]
    }

    static func parse(_ text: String, locale: Locale = .current) -> Double? {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let separator = locale.decimalSeparator ?? "."
        if separator != "." { value = value.replacingOccurrences(of: separator, with: ".") }
        // Full decimal input only: no grouping, exponents, NaN or infinity.
        guard value.range(of: #"^[+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)$"#, options: .regularExpression) != nil,
              let number = Double(value), number.isFinite else { return nil }
        return number
    }

    static func from(latitude: String, longitude: String, locale: Locale = .current) -> Self? {
        guard let lat = parse(latitude, locale: locale), let lon = parse(longitude, locale: locale) else { return nil }
        let coordinate = Self(latitude: lat, longitude: lon)
        return coordinate.isValid ? coordinate : nil
    }
}
