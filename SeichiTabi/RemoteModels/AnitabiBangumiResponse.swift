import Foundation

nonisolated struct AnitabiDetailPoint: Decodable, Sendable {
    let id: String
    let cn: String?
    let name: String
    let image: String?
    let origin: String?
    let originURL: String?
}
