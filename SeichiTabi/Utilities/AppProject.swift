import Foundation

nonisolated enum AppProject {
    static let repository = "Rinko-krdk/SeichiTabi"
    static let clientID = "github.com/\(repository)"
    static let repositoryURL = "https://\(clientID)"

    static var userAgent: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        return "\(repository)/\(version) (\(repositoryURL))"
    }
}
