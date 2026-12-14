import MapKit

nonisolated struct AtlasViewport: Equatable, Sendable {
    enum SpotDisplay: Equatable, Sendable {
        case hidden
        case lowDensity
        case normal
    }

    enum PreviewLevel: Equatable, Sendable {
        case regional, city, street

        private static let cityDistance = 25_000.0
        private static let streetDistance = 2_500.0
        private static let buffer = 0.1

        static func level(distance: Double, previous: Self?) -> Self {
            guard distance.isFinite, distance > 0 else { return .regional }
            var city = cityDistance
            var street = streetDistance
            if let previous {
                city *= previous == .regional ? 1 - buffer : 1 + buffer
                street *= previous == .street ? 1 + buffer : 1 - buffer
            }
            if distance > city { return .regional }
            return distance > street ? .city : .street
        }
    }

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

    /// Largest visible dimension in metres at the centre latitude.
    var visibleSpanMeters: Double {
        guard width.isFinite, height.isFinite, width > 0, height > 0, x.isFinite, y.isFinite else { return 0 }
        let centre = MKMapPoint(x: x + width / 2, y: y + height / 2).coordinate
        return max(width, height) * MKMetersPerMapPointAtLatitude(centre.latitude)
    }

    /// Hysteresis keeps the marker layer from flickering at the zoom thresholds.
    func spotDisplay(previous: SpotDisplay?) -> SpotDisplay {
        Self.spotDisplay(forVisibleSpanMeters: visibleSpanMeters, previous: previous)
    }

    nonisolated static func spotDisplay(
        forVisibleSpanMeters span: Double,
        previous: SpotDisplay?
    ) -> SpotDisplay {
        guard span.isFinite, span > 0 else { return .hidden }
        let kilometres = span / 1_000
        switch previous {
        case .hidden:
            if kilometres < 45 { return .normal }
            if kilometres < 190 { return .lowDensity }
            return .hidden
        case .normal:
            if kilometres <= 55 { return .normal }
            if kilometres <= 205 { return .lowDensity }
            return .hidden
        case .lowDensity, .none:
            if kilometres < 45 { return .normal }
            if kilometres > 205 { return .hidden }
            return .lowDensity
        }
    }

    // Only exploration markers compete for a grid cell.
    func markers(
        in works: [AtlasWork],
        filter: AtlasFilter,
        focused: AnitabiSourceKey?,
        display: SpotDisplay = .normal
    ) -> [AtlasPoint] {
        if let id = filter.workID {
            // The catalogue validates every coordinate before publishing the work.
            return works.first { $0.id == id }?.points ?? []
        }
        guard display != .hidden,
              width.isFinite, height.isFinite, width > 0, height > 0, x.isFinite, y.isFinite else { return [] }
        let columns: Int
        let rows: Int
        switch display {
        case .hidden:
            return []
        case .lowDensity:
            (columns, rows) = (4, 6)
        case .normal:
            if cameraDistance > 250_000 {
                (columns, rows) = (3, 4)
            } else if cameraDistance > 25_000 {
                (columns, rows) = (5, 7)
            } else {
                (columns, rows) = (8, 12)
            }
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
