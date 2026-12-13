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

final class AnitabiAPIService {
    private let baseURL = URL(string: "https://api.anitabi.cn")!

    private func get<T: Decodable>(_ path: String, query: [URLQueryItem] = [], as type: T.Type) async throws -> T {
        var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)
        if !query.isEmpty { components?.queryItems = query }
        guard let url = components?.url else { throw AnitabiAPIError.invalidURL }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue(AppProject.userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw AnitabiAPIError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw AnitabiAPIError.badStatusCode(http.statusCode) }
        return try JSONDecoder().decode(T.self, from: data)
    }

    func fetchDetails(subjectID: Int, onlyWithImages: Bool = false) async throws -> [AnitabiDetailPoint] {
        let query = onlyWithImages ? [URLQueryItem(name: "haveImage", value: "true")] : []
        return try await get("bangumi/\(subjectID)/points/detail", query: query, as: [AnitabiDetailPoint].self)
    }

    func search(_ keyword: String, offset: Int) async throws -> BangumiSearchPage {
        var components = URLComponents(string: "https://api.bgm.tv/v0/search/subjects")!
        components.queryItems = [URLQueryItem(name: "limit", value: "20"), URLQueryItem(name: "offset", value: String(offset))]
        guard let url = components.url else { throw AnitabiAPIError.invalidURL }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(AppProject.userAgent, forHTTPHeaderField: "User-Agent")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["keyword": keyword, "sort": "match", "filter": ["type": [2]]])
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw AnitabiAPIError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw AnitabiAPIError.badStatusCode(http.statusCode) }
        return try JSONDecoder().decode(BangumiSearchPage.self, from: data)
    }
}
