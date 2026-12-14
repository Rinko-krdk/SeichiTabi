import Foundation
import Testing
@testable import SeichiTabi

@MainActor
struct AnitabiDetailsTests {
    @Test func detailDecodingHandlesMixedEpisodesAndMissingCoordinates() throws {
        let json = """
        [{"id":"a","name":"A","geo":[35,139],"ep":"SP","origin":"Example","originURL":"https://example.com"},
         {"id":"b","name":"B","ep":1},{"id":"c","name":"C","geo":"invalid"}]
        """
        let points = try JSONDecoder().decode([AnitabiDetailPoint].self, from: Data(json.utf8))
        #expect(points.count == 3 && points[0].geo == [35,139])
        #expect(points[1].geo == nil && points[2].geo == nil)
        #expect(points[0].origin == "Example")
    }
}
