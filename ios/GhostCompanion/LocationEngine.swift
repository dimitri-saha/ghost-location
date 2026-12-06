import Foundation
#if canImport(IDevice)
import IDevice
#endif

/// Talks to this iPhone's own developer services through the loopback VPN, the same
/// chain Ghost's desktop sidecar uses: lockdown → CoreDeviceProxy → RSD → DVT LocationSimulation.
/// Every call blocks on idevice's runtime, so callers keep it off the main thread.
final class LocationEngine {
    enum EngineError: LocalizedError {
        case device(String)
        case notBuilt
        case notConnected
        case developerImageMissing

        var errorDescription: String? {
            switch self {
            case .device(let message): return message
            case .notBuilt: return "The idevice library is not linked. Run ios/scripts/build-idevice.sh, then rebuild."
            case .notConnected: return "Not connected to developer services."
            case .developerImageMissing: return "Developer services are not mounted. Connect to Ghost on your computer and choose Create iPhone pairing file (needed after every restart)."
            }
        }
    }

    private var setLocation: ((Double, Double) throws -> Void)?
    private var clearLocation: (() throws -> Void)?
    private var teardown: [() -> Void] = []

    var isConnected: Bool { setLocation != nil }

    func set(latitude: Double, longitude: Double) throws {
        guard let setLocation else { throw EngineError.notConnected }
        try setLocation(latitude, longitude)
    }

    func clear() throws {
        guard let clearLocation else { throw EngineError.notConnected }
        try clearLocation()
    }

    func close() {
        setLocation = nil
        clearLocation = nil
        // Free in reverse creation order: each handle may borrow the one created before it.
        teardown.reversed().forEach { $0() }
        teardown = []
    }

    deinit { close() }

#if canImport(IDevice)
    func connect(pairingFile: Data, host: String) throws {
        close()
        do { try open(pairingFile: pairingFile, host: host) } catch { close(); throw error }
    }

    private func check(_ error: UnsafeMutablePointer<IdeviceFfiError>?) throws {
        guard let error else { return }
        let message = error.pointee.message.map { String(cString: $0) } ?? "Device error \(error.pointee.code)"
        idevice_error_free(error)
        throw EngineError.device(message)
    }

    private func open(pairingFile: Data, host: String) throws {
        var pairing: OpaquePointer?
        try pairingFile.withUnsafeBytes { bytes in
            try check(idevice_pairing_file_from_bytes(bytes.bindMemory(to: UInt8.self).baseAddress, UInt(bytes.count), &pairing))
        }

        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = UInt16(LOCKDOWN_PORT).bigEndian
        guard inet_pton(AF_INET, host, &address.sin_addr) == 1 else {
            idevice_pairing_file_free(pairing)
            throw EngineError.device("Device address \(host) is not a valid IPv4 address.")
        }

        var provider: OpaquePointer?
        let providerError = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                idevice_tcp_provider_new($0, pairing, "GhostCompanion", &provider)
            }
        }
        if providerError != nil { idevice_pairing_file_free(pairing) }  // consumed only on success
        try check(providerError)
        defer { idevice_provider_free(provider) }

        var proxy: OpaquePointer?
        try check(core_device_proxy_connect(provider, &proxy))
        var rsdPort: UInt16 = 0
        do { try check(core_device_proxy_get_server_rsd_port(proxy, &rsdPort)) } catch { core_device_proxy_free(proxy); throw error }

        var adapter: OpaquePointer?
        try check(core_device_proxy_create_tcp_adapter(proxy, &adapter))  // consumes proxy
        teardown.append { adapter_free(adapter) }

        var stream: OpaquePointer?
        try check(adapter_connect(adapter, rsdPort, &stream))
        var handshake: OpaquePointer?
        try check(rsd_handshake_new(stream, &handshake))  // consumes stream
        teardown.append { rsd_handshake_free(handshake) }

        var available = false
        try check(rsd_service_available(handshake, "com.apple.instruments.dtservicehub", &available))
        guard available else { throw EngineError.developerImageMissing }

        var server: OpaquePointer?
        try check(remote_server_connect_rsd(adapter, handshake, &server))
        teardown.append { remote_server_free(server) }

        var simulation: OpaquePointer?
        try check(location_simulation_new(server, &simulation))
        teardown.append { location_simulation_free(simulation) }

        setLocation = { [unowned self] in try self.check(location_simulation_set(simulation, $0, $1)) }
        clearLocation = { [unowned self] in try self.check(location_simulation_clear(simulation)) }
    }
#else
    func connect(pairingFile: Data, host: String) throws { throw EngineError.notBuilt }
#endif
}
