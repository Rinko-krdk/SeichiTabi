import Foundation

nonisolated struct AnitabiSourceKey: Hashable {
    let bangumiID: Int
    let pointID: String

    init?(bangumiID: Int, pointID: String) {
        let pointID = pointID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard bangumiID > 0, !pointID.isEmpty else { return nil }
        self.bangumiID = bangumiID
        self.pointID = pointID
    }
}
