import SwiftUI
import MapKit
import UniformTypeIdentifiers

struct ContentView: View {
    enum Mode: String, CaseIterable { case place = "Place", route = "Route" }

    @Environment(AppModel.self) private var model
    @State private var saved = SavedPlaces()
    @State private var mode = Mode.place
    @State private var pin: Place?
    @State private var stops: [Place] = []
    @State private var planned: PlannedRoute?
    @State private var planning = false
    @State private var camera = MapCameraPosition.automatic
    @State private var visibleRegion: MKCoordinateRegion?
    @State private var query = ""
    @State private var results: [Place] = []
    @State private var notice: String?
    @State private var importing = false
    @State private var settings = false
    @State private var showingSaved = false
    @State private var naming = false
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            MapReader { proxy in
                Map(position: $camera) {
                    if mode == .place, let pin { Marker(pin.name, coordinate: pin.coordinate) }
                    if mode == .route {
                        ForEach(Array(stops.enumerated()), id: \.element.id) { index, stop in
                            Marker("\(index + 1)", coordinate: stop.coordinate).tint(.orange)
                        }
                        if let path = model.route?.path ?? planned?.path { MapPolyline(coordinates: path.coordinates).stroke(.blue, lineWidth: 4) }
                    }
                    if let applied = model.applied {
                        Annotation("Phone", coordinate: applied) { Image(systemName: "location.fill").foregroundStyle(.blue) }
                    }
                }
                .onMapCameraChange { visibleRegion = $0.region }
                .onTapGesture { point in
                    if let c = proxy.convert(point, from: .local) { choose(.unnamed(c), move: false) }
                }
            }
            .overlay(alignment: .top) { resultsList }
            .safeAreaInset(edge: .bottom) { panel }
            .searchable(text: $query, prompt: "Search places")
            .onSubmit(of: .search) { Task { await search() } }
            .onChange(of: query) { if query.isEmpty { results = [] } }
            .toolbar {
                Button("Saved places", systemImage: "star") { showingSaved = true }
                Button("Settings", systemImage: "gearshape") { settings = true }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.propertyList, .xml, .data]) { result in
            if case .success(let url) = result { model.importPairingFile(from: url) }
        }
        .sheet(isPresented: $settings) { SettingsView().environment(model) }
        .sheet(isPresented: $showingSaved) {
            SavedPlacesView(saved: saved) { choose($0, move: true); showingSaved = false }
        }
        .alert("Save place", isPresented: $naming) {
            TextField("Name", text: $newName)
            Button("Save") { if let pin { saved.save(Place(name: newName.isEmpty ? pin.name : newName, coordinate: pin.coordinate)) } }
            Button("Cancel", role: .cancel) {}
        }
    }

    // MARK: Search

    @ViewBuilder private var resultsList: some View {
        if !results.isEmpty {
            List(results) { place in
                Button { choose(place, move: true); results = []; query = "" } label: {
                    VStack(alignment: .leading) {
                        Text(place.name)
                        if let detail = place.detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
                    }
                }
            }
            .listStyle(.plain)
            .frame(maxHeight: 280)
            .clipShape(.rect(cornerRadius: 12))
            .padding(.horizontal)
        }
    }

    private func search() async {
        do {
            results = try await PlaceSearch.search(query, near: visibleRegion)
            notice = results.isEmpty ? "No places found." : nil
        } catch { notice = error.localizedDescription }
    }

    /// A map tap, search result or saved place: the pin in Place mode, the next stop in Route mode.
    private func choose(_ place: Place, move: Bool) {
        notice = nil
        switch mode {
        case .place: pin = place
        case .route:
            guard model.route == nil else { notice = "Restore before changing the route."; return }
            guard stops.count < RoutePlanner.maxStops else { notice = "A route can have up to \(RoutePlanner.maxStops) stops."; return }
            stops.append(place); planned = nil
        }
        if move { camera = .region(MKCoordinateRegion(center: place.coordinate, latitudinalMeters: 2000, longitudinalMeters: 2000)) }
    }

    // MARK: Bottom panel

    private var panel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(notice ?? statusText).font(.subheadline).foregroundStyle(isError || notice != nil ? .red : .secondary)
            if !model.hasPairingFile {
                Button("Import pairing file") { importing = true }.buttonStyle(.borderedProminent)
            } else {
                Picker("Mode", selection: $mode) { ForEach(Mode.allCases, id: \.self) { Text($0.rawValue) } }
                    .pickerStyle(.segmented)
                    .disabled(model.route != nil)
                if mode == .place { placeControls } else { routeControls }
            }
        }
        .padding()
        .background(.regularMaterial, in: .rect(cornerRadius: 16))
        .padding()
    }

    private var busy: Bool { model.status == .working }

    private var placeControls: some View {
        HStack {
            Button(model.applied == nil || model.route != nil ? "Set location" : "Update location") {
                if let pin { Task { await model.apply(pin.coordinate) } }
            }
            .buttonStyle(.borderedProminent)
            .disabled(pin == nil || busy)
            restoreButton
            Spacer()
            Button("Save place", systemImage: "star") { newName = pin?.name ?? ""; naming = true }
                .labelStyle(.iconOnly)
                .disabled(pin == nil)
        }
    }

    @ViewBuilder private var routeControls: some View {
        if let route = model.route {
            ProgressView(value: route.traveled, total: route.path.distance)
            Text("\(route.speedMph) mph · \(distance(route.traveled)) of \(distance(route.path.distance)) · \(minutes(route.remaining)) left").font(.caption).foregroundStyle(.secondary)
            HStack {
                Button(route.running ? "Pause" : "Resume") { Task { await model.toggleRoute() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(route.finished || busy)
                restoreButton
            }
        } else {
            if !stops.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(Array(stops.enumerated()), id: \.element.id) { index, stop in
                            Button { stops.remove(at: index); planned = nil } label: {
                                Label("\(index + 1). \(stop.name)", systemImage: "xmark.circle.fill").lineLimit(1)
                            }
                            .buttonStyle(.bordered).controlSize(.small)
                        }
                    }
                }
            }
            if let planned {
                Text("\(distance(planned.path.distance)) · about \(minutes(planned.timeline.duration)) · \(controlsText(planned))").font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                if let planned {
                    Button("Start route") { Task { await model.startRoute(planned) } }
                        .buttonStyle(.borderedProminent).disabled(busy)
                } else {
                    Button(planning ? "Planning…" : "Plan route") { Task { await plan() } }
                        .buttonStyle(.borderedProminent).disabled(stops.count < 2 || planning)
                }
                if model.applied != nil { restoreButton }
            }
        }
    }

    private var restoreButton: some View {
        Button("Restore", role: .destructive) { Task { await model.restore() } }
            .buttonStyle(.bordered)
            .disabled(model.applied == nil || busy)
    }

    private func plan() async {
        planning = true
        defer { planning = false }
        do { planned = try await RoutePlanner.plan(stops); notice = nil }
        catch { notice = error.localizedDescription }
    }

    private func minutes(_ seconds: Double) -> String { "\(max(1, Int((seconds / 60).rounded()))) min" }

    private func controlsText(_ plan: PlannedRoute) -> String {
        guard plan.controlsKnown else { return "stop signs unavailable" }
        return "\(plan.stopSigns) stop sign\(plan.stopSigns == 1 ? "" : "s"), \(plan.trafficSignals) light\(plan.trafficSignals == 1 ? "" : "s")"
    }

    private func distance(_ meters: Double) -> String {
        Measurement(value: meters, unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .road))
    }

    private var isError: Bool { if case .error = model.status { true } else { false } }

    private var statusText: String {
        switch model.status {
        case .idle: !model.hasPairingFile ? "Create a pairing file in Ghost on your computer, then import it." : mode == .route ? "Tap the map or search to add stops." : "Choose a place on the map or search."
        case .working: "Working…"
        case .active:
            if model.reconnecting { "Connection lost. Reconnecting when the iPhone is on Wi-Fi with LocalDevVPN on…" }
            else if let route = model.route { route.finished ? "Route finished. Holding the last point." : route.running ? "Driving at road speeds." : "Route paused." }
            else { "Location set. Ghost keeps it while running in the background." }
        case .error(let message): message
        }
    }
}

struct SavedPlacesView: View {
    let saved: SavedPlaces
    let select: (Place) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(saved.all) { place in Button(place.name) { select(place) } }
                    .onDelete { saved.delete(at: $0) }
            }
            .overlay { if saved.all.isEmpty { ContentUnavailableView("No saved places", systemImage: "star", description: Text("Drop a pin, then tap the star to save it.")) } }
            .navigationTitle("Saved places")
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var importing = false

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section {
                    TextField("Device address", text: $model.deviceHost).keyboardType(.decimalPad)
                } header: { Text("Loopback VPN") } footer: {
                    Text("Join a Wi-Fi network (any network, or a hotspot) and turn on LocalDevVPN before setting a location: iOS refuses the connection on cellular alone. After switching networks, turn LocalDevVPN off and on. Its default address is 10.7.0.1.")
                }
                Section {
                    Button("Replace pairing file") { importing = true }
                } footer: {
                    Text("After a restart, connect to Ghost on your computer, create a new pairing file and import it here.")
                }
                Section {
                    Text("Allow location access when asked. While a location is set, Ghost uses background location updates so it keeps running after you switch apps. The blue status-bar indicator shows it is active; Restore stops it.")
                        .font(.footnote).foregroundStyle(.secondary)
                } header: { Text("Background") }
            }
            .navigationTitle("Settings")
            .toolbar { Button("Done") { dismiss() } }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.propertyList, .xml, .data]) { result in
                if case .success(let url) = result { model.importPairingFile(from: url) }
            }
        }
    }
}
