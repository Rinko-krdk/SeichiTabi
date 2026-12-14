import Foundation

enum AnitabiAPIError: LocalizedError {
    case invalidURL, invalidResponse, badStatusCode(Int)
    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Invalid URL."
        case .invalidResponse: return "Invalid server response."
        case .badStatusCode(404): return "This work was not found in Anitabi."
        case .badStatusCode(let code): return "Server returned HTTP \(code)."
        }
    }
}

/// Used only by the Debug Atlas public-screenshot fallback. User data does not depend on this service.
final class AnitabiAPIService {
    private let baseURL = URL(string: "https://api.anitabi.cn")!

    func fetchDetails(subjectID: Int, onlyWithImages: Bool = false) async throws -> [AnitabiDetailPoint] {
        var components = URLComponents(
            url: baseURL.appendingPathComponent("bangumi/\(subjectID)/points/detail"),
            resolvingAgainstBaseURL: false
        )
        if onlyWithImages { components?.queryItems = [URLQueryItem(name: "haveImage", value: "true")] }
        guard let url = components?.url else { throw AnitabiAPIError.invalidURL }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue(AppProject.userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw AnitabiAPIError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw AnitabiAPIError.badStatusCode(http.statusCode) }
        return try JSONDecoder().decode([AnitabiDetailPoint].self, from: data)
    }
}
