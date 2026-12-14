import Foundation
import IOBluetooth

public enum ConnectionState: String, Codable {
    case unavailable
    case idle
    case advertising
    case paired
    case connected
}

public struct BluetoothStatus: Codable {
    public var adapterAvailable = false
    public var adapterName = "Unknown"
    public var address = "Unavailable"
    public var chipset = "Unknown"
    public var peripheralSupported = false
    public var advertising = false
    public var advertisementStatus = "Not started"
    public var emulationStatus = "Experimental Classic HID service"
    public var connection: ConnectionState = .unavailable
    public var note = "NX-JCE can publish a temporary Classic HID SDP service. Switch pairing and Nintendo handshake remain unverified."
}

public struct DiagnosticsSnapshot: Codable {
    public var backendRunning = true
    public var websocketClients = 0
    public var eventsPerSecond = 0
    public var lastReportAt: Date?
    public var accessibilityTrusted = false
    public var latencyMilliseconds = 0.0
}

public final class AppStateStore: @unchecked Sendable {
    private let lock = NSLock()
    private var bluetooth = BluetoothStatus()
    private var diagnostics = DiagnosticsSnapshot()

    public init() { refreshBluetooth() }

    public func snapshot(engine: ControllerEngine) -> [String: Any] {
        lock.lock()
        let bt = bluetooth
        let diag = diagnostics
        lock.unlock()
        return ["controller": engine.snapshot(), "bluetooth": bt, "diagnostics": diag]
    }

    public func bluetoothSnapshot() -> BluetoothStatus {
        lock.lock(); defer { lock.unlock() }; return bluetooth
    }

    public func diagnosticsSnapshot() -> DiagnosticsSnapshot {
        lock.lock(); defer { lock.unlock() }; return diagnostics
    }

    public func updateDiagnostics(_ body: (inout DiagnosticsSnapshot) -> Void) {
        lock.lock(); body(&diagnostics); lock.unlock()
    }

    public func updateBluetooth(_ body: (inout BluetoothStatus) -> Void) {
        lock.lock(); body(&bluetooth); lock.unlock()
    }

    public func refreshBluetooth() {
        var next = BluetoothStatus()
        if let controller = IOBluetoothHostController.default() {
            next.adapterAvailable = true
            next.adapterName = controller.nameAsString() ?? "Built-in Bluetooth"
            next.address = controller.addressAsString() ?? "Available"
            next.chipset = "macOS-managed host controller"
            next.connection = .idle
        }
        lock.lock(); bluetooth = next; lock.unlock()
    }
}

public struct JSONStateEnvelope: Codable {
    public let controller: ControllerState
    public let bluetooth: BluetoothStatus
    public let diagnostics: DiagnosticsSnapshot
}

public enum StateSerialization {
    public static func encode(engine: ControllerEngine, store: AppStateStore) -> Data {
        let envelope = JSONStateEnvelope(
            controller: engine.snapshot(),
            bluetooth: store.bluetoothSnapshot(),
            diagnostics: store.diagnosticsSnapshot()
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return (try? encoder.encode(envelope)) ?? Data("{}".utf8)
    }
}
