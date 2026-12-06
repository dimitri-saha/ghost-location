import CoreLocation

/// A road path measured once so playback can find "the point N metres in" quickly.
/// Mirrors measurePath/pointAlong in backend/routing.mjs.
struct RoutePath {
    static let speedMetersPerSecond = 45 * 1609.344 / 3600  // 45 mph, same as the desktop

    let coordinates: [CLLocationCoordinate2D]
    let cumulative: [CLLocationDistance]
    var distance: CLLocationDistance { cumulative.last ?? 0 }
    var duration: TimeInterval { distance / Self.speedMetersPerSecond }

    init?(_ coordinates: [CLLocationCoordinate2D]) {
        guard coordinates.count >= 2 else { return nil }
        var cumulative: [CLLocationDistance] = [0]
        for (a, b) in zip(coordinates, coordinates.dropFirst()) {
            cumulative.append(cumulative.last! + CLLocation(latitude: a.latitude, longitude: a.longitude)
                .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude)))
        }
        guard cumulative.last! >= 1 else { return nil }
        self.coordinates = coordinates
        self.cumulative = cumulative
    }

    func point(at distance: CLLocationDistance) -> CLLocationCoordinate2D {
        let target = min(self.distance, max(0, distance))
        // First index whose cumulative distance reaches the target.
        var lo = 1, hi = cumulative.count - 1
        while lo < hi {
            let mid = (lo + hi) / 2
            if cumulative[mid] < target { lo = mid + 1 } else { hi = mid }
        }
        let a = coordinates[lo - 1], b = coordinates[lo]
        let length = cumulative[lo] - cumulative[lo - 1]
        let t = length > 0 ? (target - cumulative[lo - 1]) / length : 0
        // shortcut: linear interpolation; road segments are metres long, so the error is negligible. Roads never cross the dateline.
        return CLLocationCoordinate2D(latitude: a.latitude + (b.latitude - a.latitude) * t,
                                      longitude: a.longitude + (b.longitude - a.longitude) * t)
    }
}
