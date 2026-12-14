import Foundation

nonisolated struct AnitabiAtlasClient: Sendable {
    struct Response: Sendable {
        let data: Data
        let status: Int
        let etag: String?
        var contentType: String? = nil
    }

    enum FetchError: LocalizedError {
        case invalidResponse, unexpectedNotModified, olderIndex, invalidImage, http(Int)

        var errorDescription: String? {
            switch self {
            case .invalidResponse: "Anitabi returned an invalid response."
            case .unexpectedNotModified: "Anitabi reported no changes without a valid local copy."
            case .olderIndex: "Anitabi returned an older coordinate index."
            case .invalidImage: "The screenshot is unavailable."
            case .http(let status): "Anitabi returned HTTP \(status)."
            }
        }
    }

    let origins: [URL]
    let allowsScreenshots: Bool
    let send: @Sendable (URLRequest) async throws -> Response

    static func authorizedPreview(environment: [String: String] = ProcessInfo.processInfo.environment) -> Self? {
        #if DEBUG
        guard environment["SEICHITABI_ATLAS_STATIC_AUTHORIZED"] == "1" else { return nil }
        var origins = [URL(string: "https://ww.anitabi.cn")!]
        if environment["SEICHITABI_ATLAS_MIRROR_AUTHORIZED"] == "1" {
            origins.append(URL(string: "https://w.junreimap.com")!)
        }
        return Self(origins: origins,
                    allowsScreenshots: environment["SEICHITABI_ATLAS_SCREENSHOTS_AUTHORIZED"] == "1",
                    send: { try await Self.sendRequest($0) })
        #else
        return nil
        #endif
    }

    func fetch(_ filename: String, from origin: URL, etag: String?) async throws -> Response {
        let url = origin.appendingPathComponent("d", isDirectory: true).appendingPathComponent(filename)
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        let response = try await send(request)
        try Task.checkCancellation()
        guard response.status == 200 || response.status == 304 else { throw FetchError.http(response.status) }
        return response
    }

    func screenshotURL(for detail: AtlasSpotDetail) -> URL? {
        guard allowsScreenshots, let reference = detail.imageReference,
              [detail.credit, detail.contributorID].contains(where: {
                  $0?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
              }),
              let origin = detail.catalogueOrigin ?? origins.first, origins.contains(origin),
              let components = URLComponents(string: reference),
              components.scheme == nil, components.host == nil, components.port == nil,
              components.user == nil, components.password == nil, components.fragment == nil,
              components.path.hasPrefix("/images/"),
              !components.path.split(separator: "/").contains(".."),
              let url = URL(string: reference, relativeTo: origin)?.absoluteURL,
              url.scheme == "https", url.host == origin.host else { return nil }
        return url
    }

    func screenshot(for detail: AtlasSpotDetail) async throws -> Data {
        guard let url = screenshotURL(for: detail) else { throw FetchError.invalidImage }
        return try Self.screenshotData(from: await send(URLRequest(url: url, timeoutInterval: 15)))
    }

    static func publicScreenshot(for reference: AtlasPublicScreenshot) async throws -> Data {
        try await publicScreenshot(from: reference.imageURL)
    }

    static func publicScreenshot(from url: URL) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue(AppProject.userAgent, forHTTPHeaderField: "User-Agent")
        return try screenshotData(from: await sendRequest(request))
    }

    private static func screenshotData(from response: Response) throws -> Data {
        try Task.checkCancellation()
        guard response.status == 200, response.contentType?.lowercased().hasPrefix("image/") == true,
              !response.data.isEmpty, response.data.count <= 8 * 1024 * 1024 else { throw FetchError.invalidImage }
        return response.data
    }

    private static func sendRequest(_ request: URLRequest) async throws -> Response {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw FetchError.invalidResponse }
        return Response(data: data, status: http.statusCode, etag: http.value(forHTTPHeaderField: "ETag"),
                        contentType: http.value(forHTTPHeaderField: "Content-Type"))
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.timeoutIntervalForResource = 30
        return URLSession(configuration: configuration, delegate: RejectHTTPRedirects(), delegateQueue: nil)
    }()
}
