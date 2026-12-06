import SwiftUI
import CoreLocation

@main
struct GhostApp: App {
    @State private var model = AppModel()
    var body: some Scene {
        WindowGroup { ContentView().environment(model) }
    }
}

extension LocationEngine: @unchecked Sendable {}  // only touched on AppModel.queue

@MainActor @Observable
final class AppModel {
    enum Status: Equatable { case idle, working, active, error(String) }
    struct Route {
        let plan: PlannedRoute
        var elapsed: TimeInterval = 0
        var traveled: CLLocationDistance = 0
        var speedMph = 0
        var running = true
        var path: RoutePath { plan.path }
        var finished: Bool { elapsed >= plan.timeline.duration }
        var remaining: TimeInterval { max(0, plan.timeline.duration - elapsed) }
    }

    var status: Status = .idle
    var applied: CLLocationCoordinate2D?
    var route: Route?
    /// The connection dropped (usually Wi-Fi went away); the loop keeps retrying and holds the route still.
    private(set) var reconnecting = false
    var hasPairingFile = FileManager.default.fileExists(atPath: AppModel.pairingURL.path)
    /// LocalDevVPN routes this address back to the phone's own lockdownd.
    var deviceHost = UserDefaults.standard.string(forKey: "deviceHost") ?? "10.7.0.1" {
        didSet { UserDefaults.standard.set(deviceHost, forKey: "deviceHost") }
    }

    private let engine = LocationEngine()
    private let queue = DispatchQueue(label: "ghost.engine")
    private let background = BackgroundKeeper()
    private var refresh: Task<Void, Never>?
    private var lastTick = ContinuousClock.now

    nonisolated static let pairingURL = URL.applicationSupportDirectory.appending(path: "pairing.plist")

    func importPairingFile(from url: URL) {
        do {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            guard (try? PropertyListSerialization.propertyList(from: data, format: nil)) is [String: Any] else {
                throw LocationEngine.EngineError.device("That file is not a Ghost pairing file.")
            }
            try FileManager.default.createDirectory(at: AppModel.pairingURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            // Holds the private key for this phone's trust: keep it encrypted while locked.
            try data.write(to: AppModel.pairingURL, options: [.atomic, .completeFileProtection])
            hasPairingFile = true
            status = .idle
        } catch { status = .error(error.localizedDescription) }
    }

    /// Fixed location. Replaces any route.
    func apply(_ coordinate: CLLocationCoordinate2D) async {
        route = nil
        await send(coordinate)
    }

    func startRoute(_ plan: PlannedRoute) async {
        route = nil
        await send(plan.path.point(at: 0))
        if status == .active { route = Route(plan: plan); lastTick = .now }
    }

    func toggleRoute() async {
        guard var current = route, !current.finished else { return }
        current.running.toggle()
        route = current
        lastTick = .now  // resume from where it paused, not from wall-clock time spent paused
        // After an error the loop has stopped: reconnect at the held point, which restarts it.
        if current.running, case .error = status { await send(current.path.point(at: current.traveled)) }
    }

    func restore() async {
        refresh?.cancel()
        reconnecting = false
        status = .working
        do {
            let host = deviceHost, engine = engine
            try await run { try AppModel.connectIfNeeded(engine, host: host); try engine.clear(); engine.close() }
            applied = nil
            route = nil
            background.stop()
            status = .idle
        } catch { fail(error) }
    }

    private func send(_ coordinate: CLLocationCoordinate2D) async {
        status = .working
        do {
            let host = deviceHost, engine = engine
            try await run {
                try AppModel.connectIfNeeded(engine, host: host)
                try engine.set(latitude: coordinate.latitude, longitude: coordinate.longitude)
            }
            applied = coordinate
            status = .active
            background.start()
            startRefresh()
        } catch { fail(error) }
    }

    /// Once a second, like the desktop: advance a running route, otherwise reassert the fixed point.
    /// A lost connection doesn't stop it: it reconnects on later ticks and the route waits meanwhile.
    private func startRefresh() {
        refresh?.cancel()
        reconnecting = false
        refresh = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled else { return }
                if self.reconnecting { self.lastTick = .now }  // don't drive ahead while the phone can't follow
                guard let point = self.reconnecting ? self.heldPoint : self.advance() else { return }
                let engine = self.engine, host = self.deviceHost
                do {
                    try await self.run {
                        try AppModel.connectIfNeeded(engine, host: host)
                        try engine.set(latitude: point.latitude, longitude: point.longitude)
                    }
                    self.reconnecting = false
                    self.applied = point
                } catch {
                    guard !Task.isCancelled else { return }
                    self.reconnecting = true
                    await withCheckedContinuation { done in self.queue.async { engine.close(); done.resume() } }
                }
            }
        }
    }

    private var heldPoint: CLLocationCoordinate2D? {
        if let route { return route.path.point(at: route.traveled) }
        return applied
    }

    private func advance() -> CLLocationCoordinate2D? {
        let now = ContinuousClock.now, elapsed = now - lastTick
        lastTick = now
        guard var current = route, current.running else { return applied }
        // Cap a long stall (suspended app) so the phone does not jump far ahead in one step.
        let seconds = min(5, Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18)
        current.elapsed += seconds
        let traveled = Drive.distance(current.plan.timeline, at: current.elapsed)
        current.speedMph = seconds > 0 ? Int(((traveled - current.traveled) / seconds / Drive.mph).rounded()) : 0
        current.traveled = traveled
        if current.finished { current.running = false; current.speedMph = 0 }
        route = current
        return current.path.point(at: current.traveled)
    }

    private nonisolated static func connectIfNeeded(_ engine: LocationEngine, host: String) throws {
        if !engine.isConnected { try engine.connect(pairingFile: try Data(contentsOf: pairingURL), host: host) }
    }

    private func fail(_ error: Error) {
        refresh?.cancel()
        reconnecting = false
        route?.running = false
        let engine = engine
        queue.async { engine.close() }
        status = .error(error.localizedDescription)
    }

    private func run(_ work: @escaping @Sendable () throws -> Void) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            queue.async { done.resume(with: Result { try work() }) }
        }
    }
}

/// Keeps the app running while a location is simulated: iOS lets an app with active
/// background location updates keep executing, so the once-a-second loop continues.
final class BackgroundKeeper: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyThreeKilometers  // cheapest mode that still counts
        manager.pausesLocationUpdatesAutomatically = false
        manager.showsBackgroundLocationIndicator = true  // the blue status-bar pill tells you it is running
    }

    func start() {
        manager.requestWhenInUseAuthorization()
        manager.allowsBackgroundLocationUpdates = true
        manager.startUpdatingLocation()
    }

    func stop() {
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {}
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}
