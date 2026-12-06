import Foundation
import CoreLocation

struct PlannedRoute {
    let path: RoutePath
    let timeline: Drive.Timeline
    let stopSigns: Int
    let trafficSignals: Int
    let controlsKnown: Bool  // false when the stop-sign lookup was skipped or failed
}

/// Plans a drive the same way as the desktop (backend/routing.mjs): OSRM road route with
/// per-street speeds and turns, plus stop signs and lights from OpenStreetMap.
enum RoutePlanner {
    static let maxStops = 12  // same limit as the desktop
    static let overpassURLs = ["https://overpass-api.de/api/interpreter", "https://overpass.private.coffee/api/interpreter"]
    static let maxStopLookupDegrees = 0.3  // skip the stop-sign lookup for long trips: the area query would be huge

    static func plan(_ stops: [Place], random: @escaping () -> Double = { Double.random(in: 0..<1) }) async throws -> PlannedRoute {
        guard (2...maxStops).contains(stops.count) else { throw LocationEngine.EngineError.device("Add between 2 and \(maxStops) stops.") }
        let coordinates = stops.map { "\($0.longitude),\($0.latitude)" }.joined(separator: ";")
        let radiuses = stops.map { _ in "1000" }.joined(separator: ";")
        let url = URL(string: "https://router.project-osrm.org/route/v1/driving/\(coordinates)?overview=full&geometries=geojson&steps=true&annotations=distance,duration&alternatives=false&radiuses=\(radiuses)")!
        let response: OSRM.Response
        do { response = try JSONDecoder().decode(OSRM.Response.self, from: try await fetch(URLRequest(url: url))) }
        catch { throw LocationEngine.EngineError.device("Could not plan the road route. Check your internet connection and try again.") }
        guard response.code == "Ok", let route = response.routes?.first,
              let path = RoutePath(route.geometry.coordinates.compactMap { $0.count == 2 ? CLLocationCoordinate2D(latitude: $0[1], longitude: $0[0]) : nil })
        else { throw LocationEngine.EngineError.device("No drivable route found. Move the stops closer to connected roads.") }

        let controls = await trafficControls(on: path)
        let timeline = Drive.buildTimeline(
            distance: path.distance, speedAt: roadSpeeds(route, distance: path.distance),
            slowZones: turns(route, on: path) + controls.slowZones,
            stops: controls.stops.map { Drive.Stop(distance: $0.distance, seconds: Drive.stopSeconds(kind: $0.kind, random: random)) },
            random: random)
        return PlannedRoute(path: path, timeline: timeline,
                            stopSigns: controls.stops.filter { $0.kind == "stop" }.count,
                            trafficSignals: controls.stops.filter { $0.kind == "traffic_signals" }.count,
                            controlsKnown: controls.known)
    }

    /// Typical speed by distance, from OSRM's per-segment distance and duration across all legs.
    static func roadSpeeds(_ route: OSRM.Route, distance total: Double) -> (Double) -> Double {
        var lengths: [Double] = [], speeds: [Double?] = []
        for leg in route.legs {
            guard let a = leg.annotation, !a.distance.isEmpty, a.distance.count == a.duration.count else { return { _ in RoutePath.speedMetersPerSecond } }
            for (length, seconds) in zip(a.distance, a.duration) where length > 0 { lengths.append(length); speeds.append(seconds > 0 ? length / seconds : nil) }
        }
        guard !lengths.isEmpty else { return { _ in RoutePath.speedMetersPerSecond } }
        let sum = lengths.reduce(0, +)
        let average = route.duration > 0 ? sum / route.duration : RoutePath.speedMetersPerSecond
        var filled: [Double] = []
        for speed in speeds { filled.append(speed ?? filled.last ?? average) }  // fill a missing speed from the previous segment
        let scale = total / sum  // OSRM and our measure differ slightly
        var ends: [Double] = [], running = 0.0
        for length in lengths { running += length * scale; ends.append(running) }
        return { distance in
            var lo = 0, hi = ends.count - 1
            while lo < hi { let mid = (lo + hi) / 2; if ends[mid] < distance { lo = mid + 1 } else { hi = mid } }
            // Clamp to 10–90 mph: map quirks produce crawls (stops are modelled separately) and implausible highs.
            return min(max(filled[lo], 10 * Drive.mph), 40)
        }
    }

    /// Slow zones at each turn OSRM reports, placed on the path by the maneuver's location.
    static func turns(_ route: OSRM.Route, on path: RoutePath) -> [Drive.Zone] {
        let maneuvers = route.legs.flatMap { $0.steps ?? [] }.map(\.maneuver).filter {
            $0.location.count == 2 && Drive.turnSpeed(type: $0.type, modifier: $0.modifier) != nil
        }
        let distances = Drive.locate(maneuvers.map { CLLocationCoordinate2D(latitude: $0.location[1], longitude: $0.location[0]) }, on: path)
        return zip(maneuvers, distances).compactMap { m, d in d.map { Drive.Zone(distance: $0, speed: Drive.turnSpeed(type: m.type, modifier: m.modifier)!) } }
    }

    /// Stop signs, lights and give-way signs on the route. Best effort: any failure means none.
    static func trafficControls(on path: RoutePath) async -> (stops: [(kind: String, distance: Double)], slowZones: [Drive.Zone], known: Bool) {
        let lats = path.coordinates.map(\.latitude), lons = path.coordinates.map(\.longitude)
        let (south, north, west, east) = (lats.min()!, lats.max()!, lons.min()!, lons.max()!)
        guard east - west <= maxStopLookupDegrees, north - south <= maxStopLookupDegrees else { return ([], [], false) }
        let pad = 0.0005
        let query = "[out:json][timeout:15];node[highway~\"^(stop|traffic_signals|give_way)$\"](\(south - pad),\(west - pad),\(north + pad),\(east + pad));out;"
        for server in overpassURLs {
            var request = URLRequest(url: URL(string: server)!)
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            var form = URLComponents(); form.queryItems = [URLQueryItem(name: "data", value: query)]
            request.httpBody = form.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
            guard let data = try? await fetch(request), let result = try? JSONDecoder().decode(Overpass.self, from: data) else { continue }
            let nodes = result.elements.prefix(20_000).compactMap { e -> (kind: String, point: CLLocationCoordinate2D)? in
                guard let lat = e.lat, let lon = e.lon, let kind = e.tags?["highway"] else { return nil }
                return (kind, CLLocationCoordinate2D(latitude: lat, longitude: lon))
            }
            let found = zip(nodes, Drive.locate(nodes.map(\.point), on: path)).compactMap { node, d in d.map { (kind: node.kind, distance: $0) } }
            return (Drive.merge(found.filter { $0.kind != "give_way" }),
                    found.filter { $0.kind == "give_way" }.map { Drive.Zone(distance: $0.distance, speed: 10 * Drive.mph) }, true)
        }
        return ([], [], false)
    }

    // timeoutIntervalForResource caps the whole request; a request's timeoutInterval only counts idle time, so a slow trickle never trips it.
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 15
        return URLSession(configuration: config)
    }()

    private static func fetch(_ request: URLRequest) async throws -> Data {
        var request = request
        request.setValue("GhostCompanion/0.1", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 8_000_000 else { throw URLError(.badServerResponse) }
        return data
    }
}

enum OSRM {
    struct Response: Decodable { let code: String; let routes: [Route]? }
    struct Route: Decodable { let duration: Double; let geometry: Geometry; let legs: [Leg] }
    struct Geometry: Decodable { let coordinates: [[Double]] }
    struct Leg: Decodable { let annotation: Annotation?; let steps: [Step]? }
    struct Annotation: Decodable { let distance: [Double]; let duration: [Double] }
    struct Step: Decodable { let maneuver: Maneuver }
    struct Maneuver: Decodable { let type: String; let modifier: String?; let location: [Double] }
}

struct Overpass: Decodable {
    struct Element: Decodable { let lat: Double?; let lon: Double?; let tags: [String: String]? }
    let elements: [Element]
}
