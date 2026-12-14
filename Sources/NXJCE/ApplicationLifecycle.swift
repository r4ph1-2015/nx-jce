import AppKit
import Foundation

public final class ApplicationLifecycle: @unchecked Sendable {
    public let engine = ControllerEngine()
    public let appState = AppStateStore()
    private var bluetooth: BluetoothManager!
    private var input: InputManager!
    private var server: LocalServer!

    public init() {
        let bluetooth = BluetoothManager(engine: engine, appState: appState)
        self.bluetooth = bluetooth
        input = InputManager(engine: engine)
        let root = Self.webRoot()
        server = LocalServer(engine: engine, appState: appState, root: root) { [weak bluetooth] in
            bluetooth?.syncController() ?? "Bluetooth manager unavailable"
        }
    }

    public func start() {
        bluetooth.start(); input.start()
        do { try server.start() } catch { NSLog("NX-JCE server error: %@", error.localizedDescription) }
        appState.updateDiagnostics { $0.accessibilityTrusted = input.accessibilityTrusted() }
        if ProcessInfo.processInfo.environment["NXJCE_NO_BROWSER"] != "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { NSWorkspace.shared.open(self.server.url) }
        }
    }

    public func stop() {
        input.stop(); bluetooth.stop(); server.stop()
        appState.updateDiagnostics { $0.backendRunning = false }
    }

    public func serverURL() -> URL { server.url }

    private static func webRoot() -> URL {
        let fm = FileManager.default
        if let override = ProcessInfo.processInfo.environment["NXJCE_WEB_ROOT"] { return URL(fileURLWithPath: override) }
        if let resource = Bundle.main.resourceURL?.appendingPathComponent("Web"), fm.fileExists(atPath: resource.path) { return resource }
        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath)
        let dev = cwd.appendingPathComponent("Frontend/dist")
        if fm.fileExists(atPath: dev.path) { return dev }
        return cwd
    }
}
