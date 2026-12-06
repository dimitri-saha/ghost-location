import Foundation
import MapKit

struct Place: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var latitude: Double
    var longitude: Double
    var detail: String?  // address line, shown under search results
    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }

    init(name: String, coordinate: CLLocationCoordinate2D, detail: String? = nil) {
        self.name = name; self.detail = detail; latitude = coordinate.latitude; longitude = coordinate.longitude
    }

    static func unnamed(_ c: CLLocationCoordinate2D) -> Place {
        Place(name: String(format: "%.5f, %.5f", c.latitude, c.longitude), coordinate: c)
    }
}

/// Saved places, stored on this phone only (like the desktop's local store).
@MainActor @Observable
final class SavedPlaces {
    private(set) var all: [Place] = (try? JSONDecoder().decode([Place].self, from: UserDefaults.standard.data(forKey: key) ?? Data())) ?? []
    private static let key = "savedPlaces"

    func save(_ place: Place) { all.removeAll { $0.id == place.id }; all.insert(place, at: 0); persist() }
    func delete(at offsets: IndexSet) { all.remove(atOffsets: offsets); persist() }
    private func persist() { UserDefaults.standard.set(try? JSONEncoder().encode(all), forKey: Self.key) }
}

enum PlaceSearch {
    static func search(_ query: String, near region: MKCoordinateRegion?) async throws -> [Place] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        if let region { request.region = region }
        let response = try await MKLocalSearch(request: request).start()
        var seen = Set<String>()  // Apple sometimes returns the same place twice
        return response.mapItems.map {
            Place(name: $0.name ?? "Result", coordinate: $0.placemark.coordinate, detail: $0.placemark.title)
        }.filter { seen.insert("\($0.name)|\($0.detail ?? "")").inserted }.prefix(10).map { $0 }
    }
}

enum RoutePlanner {
    static let maxStops = 12  // same limit as the desktop

    /// Driving route through every stop, one Apple Maps request per leg.
    static func plan(_ stops: [Place]) async throws -> RoutePath {
        guard (2...maxStops).contains(stops.count) else { throw LocationEngine.EngineError.device("Add between 2 and \(maxStops) stops.") }
        var coordinates: [CLLocationCoordinate2D] = []
        for (from, to) in zip(stops, stops.dropFirst()) {
            let request = MKDirections.Request()
            request.source = MKMapItem(placemark: MKPlacemark(coordinate: from.coordinate))
            request.destination = MKMapItem(placemark: MKPlacemark(coordinate: to.coordinate))
            request.transportType = .automobile
            guard let route = try await MKDirections(request: request).calculate().routes.first else {
                throw LocationEngine.EngineError.device("No drivable route from \(from.name) to \(to.name).")
            }
            var leg = [CLLocationCoordinate2D](repeating: .init(), count: route.polyline.pointCount)
            route.polyline.getCoordinates(&leg, range: NSRange(location: 0, length: leg.count))
            coordinates += coordinates.isEmpty ? leg : Array(leg.dropFirst())  // legs share their joining point
        }
        guard let path = RoutePath(coordinates) else { throw LocationEngine.EngineError.device("Choose stops at least a metre apart.") }
        return path
    }
}
