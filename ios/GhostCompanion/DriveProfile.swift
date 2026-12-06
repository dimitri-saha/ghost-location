import CoreLocation

/// Realistic driving: per-street speeds, slowing for turns, halting at stop signs and lights,
/// smooth acceleration. A line-for-line port of backend/drive.mjs; keep them in step.
enum Drive {
    static let stepMeters = 5.0
    static let acceleration = 2.0, braking = 2.5  // m/s², an unhurried driver
    static let mph = 0.44704
    static let stopMergeMeters = 25.0  // one junction often has several signal or stop nodes
    static let nearRouteMeters = 15.0

    struct Timeline { var t: [Double]; var d: [Double]; var duration: Double { t.last ?? 0 } }
    struct Zone { let distance: Double; let speed: Double }
    struct Stop { let distance: Double; let seconds: Double }

    /// Speed for a turn maneuver, or nil when it needs no slowdown.
    static func turnSpeed(type: String, modifier: String?) -> Double? {
        if ["on ramp", "off ramp"].contains(type) { return 30 * mph }
        if ["roundabout", "rotary", "roundabout turn", "exit roundabout", "exit rotary"].contains(type) { return 15 * mph }
        guard ["turn", "end of road", "fork", "new name", "continue", "merge"].contains(type) else { return nil }
        if modifier == "uturn" { return 5 * mph }
        if modifier?.hasPrefix("sharp") == true { return 8 * mph }
        if modifier == "left" || modifier == "right" { return 12 * mph }
        return nil  // straight or slight: keep going
    }

    /// How long to wait at a traffic control, in seconds. Signals are green about half the time.
    static func stopSeconds(kind: String, random: () -> Double) -> Double {
        if kind == "stop" { return 2 + random() * 2 }
        if kind == "traffic_signals" { return random() < 0.5 ? 0 : 5 + random() * 35 }
        return 0
    }

    static func buildTimeline(distance: Double, speedAt: (Double) -> Double, slowZones: [Zone] = [], stops: [Stop] = [],
                              random: () -> Double = { Double.random(in: 0..<1) }) -> Timeline {
        let n = max(1, Int((distance / stepMeters).rounded(.up))), ds = distance / Double(n)
        // Each ~300 m block drives a little faster or slower than typical, like real traffic.
        let blocks = (0...Int((distance / 300).rounded(.up))).map { _ in 0.9 + random() * 0.15 }
        var cap = (0...n).map { k in max(1, speedAt(Double(k) * ds) * blocks[Int(Double(k) * ds / 300)]) }
        for zone in slowZones {
            let lo = max(0, Int(((zone.distance - 15) / ds).rounded(.down))), hi = min(n, Int(((zone.distance + 15) / ds).rounded(.up)))
            if lo <= hi { for k in lo...hi { cap[k] = min(cap[k], zone.speed) } }
        }
        var waits: [Int: Double] = [:]
        for stop in stops {
            let k = min(n, max(0, Int((stop.distance / ds).rounded())))
            cap[k] = 0; waits[k, default: 0] += stop.seconds
        }
        cap[0] = 0; cap[n] = 0  // start and finish standing still
        // Forward pass limits acceleration, backward pass limits braking.
        var v = cap
        for k in stride(from: 1, through: n, by: 1) { v[k] = min(v[k], (v[k - 1] * v[k - 1] + 2 * acceleration * ds).squareRoot()) }
        for k in stride(from: n - 1, through: 0, by: -1) { v[k] = min(v[k], (v[k + 1] * v[k + 1] + 2 * braking * ds).squareRoot()) }
        var t = [0.0], d = [0.0], time = 0.0
        for k in 0..<n {
            time += 2 * ds / max(0.5, v[k] + v[k + 1])
            if let wait = waits[k + 1], wait > 0 { t.append(time); d.append(Double(k + 1) * ds); time += wait }
            t.append(time); d.append(Double(k + 1) * ds)
        }
        return Timeline(t: t, d: d)
    }

    /// Distance travelled after `seconds`, interpolating between timeline points.
    static func distance(_ timeline: Timeline, at seconds: Double) -> Double {
        let t = timeline.t, d = timeline.d
        if seconds <= 0 { return 0 }
        if seconds >= t.last! { return d.last! }
        var lo = 1, hi = t.count - 1
        while lo < hi { let mid = (lo + hi) / 2; if t[mid] < seconds { lo = mid + 1 } else { hi = mid } }
        let span = t[lo] - t[lo - 1]
        return span > 0 ? d[lo - 1] + (d[lo] - d[lo - 1]) * (seconds - t[lo - 1]) / span : d[lo]
    }

    /// Distance along the path of each point within nearRouteMeters of it, or nil.
    static func locate(_ points: [CLLocationCoordinate2D], on path: RoutePath) -> [Double?] {
        let metersPerDegree = 111_320.0
        let c = path.coordinates
        return points.map { point in
            let kx = cos(point.latitude * .pi / 180) * metersPerDegree
            var best: Double?, bestDistance = nearRouteMeters
            for i in 1..<c.count {
                // Local flat projection around the point: fine at the 15 m scale.
                let x1 = (c[i - 1].longitude - point.longitude) * kx, y1 = (c[i - 1].latitude - point.latitude) * metersPerDegree
                let x2 = (c[i].longitude - point.longitude) * kx, y2 = (c[i].latitude - point.latitude) * metersPerDegree
                if min(x1, x2) > bestDistance || max(x1, x2) < -bestDistance || min(y1, y2) > bestDistance || max(y1, y2) < -bestDistance { continue }
                let dx = x2 - x1, dy = y2 - y1, length2 = dx * dx + dy * dy
                let u = length2 > 0 ? min(1, max(0, -(x1 * dx + y1 * dy) / length2)) : 0
                let gap = hypot(x1 + u * dx, y1 + u * dy)
                if gap < bestDistance { bestDistance = gap; best = path.cumulative[i - 1] + u * (path.cumulative[i] - path.cumulative[i - 1]) }
            }
            return best
        }
    }

    /// Keeps the first of any stops closer than stopMergeMeters along the route.
    static func merge(_ stops: [(kind: String, distance: Double)]) -> [(kind: String, distance: Double)] {
        var kept: [(kind: String, distance: Double)] = []
        for stop in stops.sorted(by: { $0.distance < $1.distance }) where kept.isEmpty || stop.distance - kept.last!.distance >= stopMergeMeters { kept.append(stop) }
        return kept
    }
}
