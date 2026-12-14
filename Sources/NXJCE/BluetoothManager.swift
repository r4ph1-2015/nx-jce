import Foundation

public final class BluetoothManager: @unchecked Sendable {
    public let appState: AppStateStore
    private let engine: ControllerEngine
    private var running = false

    public init(engine: ControllerEngine, appState: AppStateStore) {
        self.engine = engine
        self.appState = appState
    }

    public func start() { running = true; appState.refreshBluetooth() }
    public func stop() { running = false; engine.emergencyStop() }

    public func startEmulation() -> String {
        guard appState.bluetoothSnapshot().adapterAvailable else { return "Bluetooth adapter unavailable" }
        return "Adapter is available, but Classic HID peripheral emulation is not exposed by supported macOS APIs."
    }

    public func stopEmulation() { stop() }
}
