import MapKit

nonisolated struct AtlasViewport: Equatable, Sendable {
    let x: Double
    let y: Double
    let width: Double
    let height: Double
    let cameraDistance: Double

    init(rect: MKMapRect, cameraDistance: Double) {
        x = rect.minX
        y = rect.minY
        width = min(rect.width, MKMapRect.world.width)
        height = rect.height
        self.cameraDistance = cameraDistance
    }

    // One representative per occupied cell. The grid is rebuilt for the current viewport only.
    func markers(in works: [AtlasWork], filter: AtlasFilter, focused: AnitabiSourceKey?) -> [AtlasPoint] {
        guard width.isFinite, height.isFinite, width > 0, height > 0, x.isFinite, y.isFinite else { return [] }
        let columns: Int
        let rows: Int
        if cameraDistance > 250_000 {
            (columns, rows) = (3, 4)
        } else if cameraDistance > 25_000 {
            (columns, rows) = (5, 7)
        } else {
            (columns, rows) = (8, 12)
        }

        let worldWidth = MKMapRect.world.width
        var cells = [AtlasPoint?](repeating: nil, count: columns * rows)
        for work in works where filter.matches(work) {
            for point in work.points {
                let projected = MKMapPoint(CLLocationCoordinate2D(
                    latitude: point.coordinate.latitude, longitude: point.coordinate.longitude
                ))
                let dy = projected.y - y
                guard (0...height).contains(dy) else { continue }
                let wrapped = (projected.x - x).truncatingRemainder(dividingBy: worldWidth)
                let dx = wrapped < 0 ? wrapped + worldWidth : wrapped
                guard (0...width).contains(dx) else { continue }

                let column = min(columns - 1, Int(dx / width * Double(columns)))
                let row = min(rows - 1, Int(dy / height * Double(rows)))
                let cell = row * columns + column
                if let current = cells[cell], current.id == focused
                    || (point.id != focused && current.priority >= point.priority) {
                    continue
                }
                cells[cell] = point
            }
        }
        return cells.compactMap { $0 }
    }
}
