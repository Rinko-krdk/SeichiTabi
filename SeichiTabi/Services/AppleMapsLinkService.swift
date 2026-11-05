import Foundation

struct AppleMapsPlace {
    let coordinate: SpotCoordinate
    let name: String?
    let address: String?
}

enum AppleMapsLinkError: LocalizedError {
    case invalidLink, notAPlace, missingCoordinate, invalidCoordinate, redirectFailed
    var errorDescription: String? {
        switch self {
        case .invalidLink: return "Paste a location link shared from Apple Maps."
        case .notAPlace: return "This is a map view or route. Share a specific place or dropped pin instead."
        case .missingCoordinate: return "This link doesn't include a precise location. You can enter the coordinates manually."
        case .invalidCoordinate: return "The link contains invalid coordinates."
        case .redirectFailed: return "Couldn't expand this Apple Maps link. Check your connection and try again."
        }
    }
}

// A short link is expanded one hop at a time. Never follow redirects to other hosts.
private final class AppleMapsNoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}

struct AppleMapsLinkService {
    private let redirect: (URL) async throws -> URL
    init(redirect: @escaping (URL) async throws -> URL = { url in
        let session = URLSession(configuration: .ephemeral, delegate: AppleMapsNoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        let (_, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (300..<400).contains(http.statusCode),
              let location = http.value(forHTTPHeaderField: "Location"),
              let next = URL(string: location, relativeTo: url)?.absoluteURL else {
            throw AppleMapsLinkError.redirectFailed
        }
        return next
    }) { self.redirect = redirect }

    static func isAllowed(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.user == nil && url.password == nil
            && (url.port == nil || url.port == 443)
            && ["maps.apple", "maps.apple.com"].contains(url.host?.lowercased() ?? "")
    }

    func resolve(_ text: String) async throws -> AppleMapsPlace {
        guard var url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)), Self.isAllowed(url) else {
            throw AppleMapsLinkError.invalidLink
        }
        for _ in 0..<5 {
            guard url.host?.lowercased() == "maps.apple" else { return try Self.parse(url) }
            do { url = try await redirect(url) }
            catch { throw AppleMapsLinkError.redirectFailed }
            guard Self.isAllowed(url) else { throw AppleMapsLinkError.invalidLink }
            try Task.checkCancellation()
        }
        throw AppleMapsLinkError.redirectFailed
    }

    static func parse(_ url: URL) throws -> AppleMapsPlace {
        guard isAllowed(url), url.host?.lowercased() == "maps.apple.com",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { throw AppleMapsLinkError.invalidLink }
        let items = components.queryItems ?? []
        func value(_ key: String) -> String? {
            guard items.filter({ $0.name == key }).count == 1 else { return nil }
            let text = items.first(where: { $0.name == key })?.value?.trimmingCharacters(in: .whitespacesAndNewlines)
            return text?.isEmpty == false ? text : nil
        }
        guard !["/frame", "/directions", "/search", "/report-a-problem"].contains(url.path),
              !items.contains(where: { ["saddr", "daddr"].contains($0.name) }) else { throw AppleMapsLinkError.notAPlace }
        // Legacy ll is a viewport center unless a q label makes it a dropped pin.
        let raw = value("coordinate") ?? (value("q") != nil ? value("ll") : nil)
        guard let raw else { throw AppleMapsLinkError.missingCoordinate }
        let parts = raw.split(separator: ",", omittingEmptySubsequences: false)
        guard parts.count == 2, let latitude = Double(parts[0].trimmingCharacters(in: .whitespaces)),
              let longitude = Double(parts[1].trimmingCharacters(in: .whitespaces)) else { throw AppleMapsLinkError.invalidCoordinate }
        let coordinate = SpotCoordinate(latitude: latitude, longitude: longitude)
        guard coordinate.isValid else { throw AppleMapsLinkError.invalidCoordinate }
        return AppleMapsPlace(coordinate: coordinate, name: value("name") ?? value("q"), address: value("address"))
    }
}
