//
//  AnitabiAPIService.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/08/17.
//

import Foundation

enum AnitabiAPIError: Error {
    case invalidURL
    case invalidResponse
    case badStatusCode(Int)
}

final class AnitabiAPIService {
    private let baseURL = URL(string: "https://api.anitabi.cn")
    
    func fetchBangumiLite(subjectID: Int) async throws -> AnitabiBangumiResponse {
        guard let baseURL else {
            throw AnitabiAPIError.invalidURL
        }
        
        let url = baseURL
            .appendingPathComponent("bangumi")
            .appendingPathComponent(String(subjectID))
            .appendingPathComponent("lite")
            
        let (data, response) = try await URLSession.shared.data(from: url)
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw AnitabiAPIError.invalidResponse
        }
        
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw AnitabiAPIError.badStatusCode(httpResponse.statusCode)
        }
        
        return try JSONDecoder().decode(AnitabiBangumiResponse.self, from: data)
    }
}
