import Foundation
import MapKit
import CamapKit

enum CampusMapDisplayMode: String, CaseIterable, Identifiable {
    case blended, drawing, original
    var id: Self { self }
    var title: String {
        switch self {
        case .blended: return String(localized: "融合")
        case .drawing: return String(localized: "仅绘制图")
        case .original: return String(localized: "仅原地图")
        }
    }
    var symbol: String {
        switch self {
        case .blended: return "square.3.layers.3d"
        case .drawing: return "map"
        case .original: return "globe.asia.australia"
        }
    }
}

/// Navigation camera preference is independent of the campus basemap mode.
enum NavigationCameraMode: String {
    case northUp, forward

    var title: String {
        switch self {
        case .northUp: return String(localized: "正北朝上")
        case .forward: return String(localized: "前进方向")
        }
    }

    var symbol: String {
        switch self {
        case .northUp: return "location.north.line.fill"
        case .forward: return "location.north.fill"
        }
    }
}

/// A visual placement is never a real calibration and never becomes a GPS origin.
nonisolated struct TemporaryCampusPlacement: Equatable, Sendable {
    var longitude: Double
    var latitude: Double
    var rotation: Double = 0
    let localAnchor: Point

    func project(_ point: Point) -> CLLocationCoordinate2D {
        let binding = CamapKit.Binding(longitude: longitude, latitude: latitude, rotation: rotation)
        let projected = binding.project(Point(point.x - localAnchor.x, point.y - localAnchor.y))
        return CLLocationCoordinate2D(latitude: projected.y, longitude: projected.x)
    }
}

nonisolated enum CampusMapGeometry {
    /// Seed an uncalibrated drawing near its campus, rather than the arbitrary
    /// initial MapKit viewport. The SDK conversion is approximate: this remains
    /// a session-only visual placement, never a real MapKit binding or GPS origin.
    static func initialPlacement(frame: SpatialFrame, points: [Point],
                                 fallbackCenter: CLLocationCoordinate2D) -> TemporaryCampusPlacement {
        // Calibration exports already contain Apple-observed coordinates. Never
        // apply the AMap conversion again, even when resetting the viewport.
        if let binding = frame.bindings["mapkit"] {
            return TemporaryCampusPlacement(longitude: binding.longitude, latitude: binding.latitude,
                                            rotation: binding.rotation, localAnchor: Point(0, 0))
        }
        if let binding = frame.bindings["amap"],
           let origin = try? CoordinateConversion.gcj02ToWGS84(Point(binding.longitude, binding.latitude)) {
            return TemporaryCampusPlacement(longitude: origin.x, latitude: origin.y,
                                            rotation: binding.rotation, localAnchor: Point(0, 0))
        }
        return TemporaryCampusPlacement(longitude: fallbackCenter.longitude, latitude: fallbackCenter.latitude,
                                        localAnchor: center(of: points))
    }

    static func points(in document: CamapDocument, frameID: String) -> [Point] {
        document.features.filter { $0.frameId == frameID }.flatMap(\.geometry.points)
        + document.nodes.filter { $0.frameId == frameID }.map(\.position)
        + document.edges.filter { $0.frameId == frameID }.flatMap(\.points)
    }

    static func center(of points: [Point]) -> Point {
        guard let first = points.first else { return Point(0, 0) }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for point in points {
            minX = min(minX, point.x); maxX = max(maxX, point.x)
            minY = min(minY, point.y); maxY = max(maxY, point.y)
        }
        return Point((minX + maxX) / 2, (minY + maxY) / 2)
    }

    static func coordinate(_ point: Point, frame: SpatialFrame,
                           temporary: TemporaryCampusPlacement?) -> CLLocationCoordinate2D? {
        guard point.x.isFinite, point.y.isFinite else { return nil }
        let coordinate: CLLocationCoordinate2D?
        if let binding = frame.bindings["mapkit"] {
            let p = binding.project(point)
            coordinate = CLLocationCoordinate2D(latitude: p.y, longitude: p.x)
        } else {
            coordinate = temporary?.project(point)
        }
        guard let coordinate, CLLocationCoordinate2DIsValid(coordinate) else { return nil }
        return coordinate
    }

    static func gpsOrigin(_ location: CLLocation, frame: SpatialFrame, now: Date = Date()) -> NavigationOrigin? {
        guard frame.bindings["mapkit"] != nil, location.horizontalAccuracy >= 0,
              location.horizontalAccuracy <= 30, abs(location.timestamp.timeIntervalSince(now)) <= 60 else { return nil }
        return .mapkit(frameID: frame.id, longitude: location.coordinate.longitude,
                       latitude: location.coordinate.latitude, accuracyMeters: location.horizontalAccuracy)
    }
}

/// Fitting uses the actual unobstructed map area, not screen-sized offsets.
nonisolated enum CampusMapViewport {
    static func fittingRect(coordinates: [CLLocationCoordinate2D], size: CGSize,
                            topInset: CGFloat, bottomInset: CGFloat, minimumMeters: Double = 80) -> MKMapRect? {
        let coordinates = coordinates.filter { CLLocationCoordinate2DIsValid($0) && $0.latitude.isFinite && $0.longitude.isFinite }
        let points = coordinates.map(MKMapPoint.init)
        guard let first = points.first, size.width > 0, size.height > 0 else { return nil }
        let top = max(0, topInset), bottom = max(0, bottomInset)
        let visibleHeight = size.height - top - bottom
        // A nearly full-height details sheet is for reading, not a tiny-map refit.
        guard visibleHeight >= max(64, size.height * 0.18) else { return nil }
        let usableWidth = max(1, size.width - 48)
        let minX = points.map(\.x).min()!, maxX = points.map(\.x).max()!
        let minY = points.map(\.y).min()!, maxY = points.map(\.y).max()!
        let metersPerPoint = MKMetersPerMapPointAtLatitude(first.coordinate.latitude)
        guard metersPerPoint.isFinite, metersPerPoint > 0 else { return nil }
        let scale = max((maxX - minX) * 1.3 / usableWidth,
                        (maxY - minY) * 1.3 / max(1, visibleHeight - 40),
                        minimumMeters / metersPerPoint / visibleHeight)
        let width = scale * size.width, height = scale * size.height
        let centerY = (minY + maxY) / 2 + scale * (bottom - top) / 2
        return MKMapRect(x: (minX + maxX) / 2 - width / 2, y: centerY - height / 2, width: width, height: height)
    }
}

/// Small deterministic screen-space clusters keep separate buildings reachable
/// without stacking a wall of labels. These points are never used as GPS.
nonisolated enum CampusMarkerLayout {
    struct Item {
        let id: String
        let point: CGPoint
    }
    struct Cluster: Identifiable {
        private(set) var items: [Item]
        private(set) var id: String
        private var sum: CGPoint
        private(set) var center: CGPoint

        init(_ first: Item) {
            items = [first]
            id = first.id
            sum = first.point
            center = first.point
        }

        // Items arrive in sorted ID order. Accumulate in that same order to
        // preserve the exact centroid and cluster membership at the threshold.
        mutating func append(_ item: Item) {
            items.append(item)
            id += "|" + item.id
            sum.x += item.point.x
            sum.y += item.point.y
            center = CGPoint(x: sum.x / CGFloat(items.count), y: sum.y / CGFloat(items.count))
        }
    }

    static func clusters(_ items: [Item], separation: CGFloat = 64) -> [Cluster] {
        var clusters: [Cluster] = []
        for item in items.filter({ $0.point.x.isFinite && $0.point.y.isFinite }).sorted(by: { $0.id < $1.id }) {
            if let index = clusters.firstIndex(where: { cluster in
                hypot(cluster.center.x - item.point.x, cluster.center.y - item.point.y) < separation
                    && cluster.items.allSatisfy { hypot($0.point.x - item.point.x, $0.point.y - item.point.y) < separation * 1.6 }
            }) {
                clusters[index].append(item)
            } else { clusters.append(Cluster(item)) }
        }
        return clusters
    }
}

/// Immutable geography for the selected frame. A camera gesture only changes
/// the final MapProxy conversion, never the campus-to-geographic projection.
nonisolated struct CampusDrawingData {
    struct Road {
        let coordinates: [CLLocationCoordinate2D]
        let closed: Bool
        let covered: Bool
    }
    struct Outline {
        let id: String
        let kind: String
        let coordinates: [CLLocationCoordinate2D]
        let polygon: Bool
        let point: Bool
    }
    struct Label {
        let id: String
        let name: String
        let building: Bool
        let center: CLLocationCoordinate2D
    }

    let roads: [Road]
    let outlines: [Outline]
    let labels: [Label]
    let calibrated: Bool

    init(document: CamapDocument, frame: SpatialFrame, placement: TemporaryCampusPlacement?) {
        calibrated = frame.bindings["mapkit"] != nil
        func project(_ point: Point) -> CLLocationCoordinate2D? {
            CampusMapGeometry.coordinate(point, frame: frame, temporary: placement)
        }
        let nodes = Dictionary(uniqueKeysWithValues: document.nodes.map { ($0.id, $0.position) })
        roads = document.edges.compactMap { edge in
            guard edge.frameId == frame.id else { return nil }
            let points = edge.points.isEmpty ? [nodes[edge.from], nodes[edge.to]].compactMap { $0 } : edge.points
            let coordinates = points.compactMap(project)
            guard !coordinates.isEmpty, coordinates.count == points.count else { return nil }
            return Road(coordinates: coordinates, closed: edge.closed, covered: edge.covered)
        }
        let generic = Set([String(localized: "建筑"), String(localized: "楼梯"), String(localized: "门"),
                           String(localized: "入口"), String(localized: "出入口")])
        var text: [Label] = []
        var shapes: [Outline] = []
        for feature in document.features where feature.frameId == frame.id && feature.levelId == nil {
            let points = feature.geometry.points
            if !feature.name.isEmpty, !generic.contains(feature.name),
               let center = project(CampusMapGeometry.center(of: points)) {
                text.append(Label(id: feature.id, name: feature.name, building: feature.kind == "building", center: center))
            }
            let coordinates = points.compactMap(project)
            guard !coordinates.isEmpty, coordinates.count == points.count else { continue }
            let polygon: Bool, point: Bool
            switch feature.geometry {
            case .polygon: polygon = true; point = false
            case .point: polygon = false; point = true
            case .line: polygon = false; point = false
            }
            shapes.append(Outline(id: feature.id, kind: feature.kind, coordinates: coordinates, polygon: polygon, point: point))
        }
        outlines = shapes
        labels = text.sorted { $0.building == $1.building ? $0.id < $1.id : $0.building }
    }
}
