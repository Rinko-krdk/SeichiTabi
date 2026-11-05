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

    private func get<T: Decodable>(_ path: String, as type: T.Type) async throws -> T {
        let url = baseURL.appendingPathComponent(path)
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let http = response as? HTTPURLResponse else { throw AnitabiAPIError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw AnitabiAPIError.badStatusCode(http.statusCode) }
        return try JSONDecoder().decode(T.self, from: data)
    }

    func fetchBangumiLite(subjectID: Int) async throws -> AnitabiBangumiResponse {
        try await get("bangumi/\(subjectID)/lite", as: AnitabiBangumiResponse.self)
    }

    func fetchDetails(subjectID: Int) async throws -> [AnitabiDetailPoint] {
        try await get("bangumi/\(subjectID)/points/detail", as: [AnitabiDetailPoint].self)
    }

    func search(_ keyword: String, offset: Int) async throws -> BangumiSearchPage {
        var components = URLComponents(string: "https://api.bgm.tv/v0/search/subjects")!
        components.queryItems = [URLQueryItem(name: "limit", value: "20"), URLQueryItem(name: "offset", value: String(offset))]
        guard let url = components.url else { throw AnitabiAPIError.invalidURL }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("VincentLTY-147/SeichiTabi/1.0 (https://github.com/VincentLTY-147/SeichiTabi)", forHTTPHeaderField: "User-Agent")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["keyword": keyword, "sort": "match", "filter": ["type": [2]]])
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw AnitabiAPIError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw AnitabiAPIError.badStatusCode(http.statusCode) }
        return try JSONDecoder().decode(BangumiSearchPage.self, from: data)
    }
}
