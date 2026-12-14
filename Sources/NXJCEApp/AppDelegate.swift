import AppKit
import NXJCE

final class AppDelegate: NSObject, NSApplicationDelegate {
    let lifecycle = ApplicationLifecycle()
    private var menuBar: MenuBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        menuBar = MenuBarController(lifecycle: lifecycle)
        lifecycle.start()
    }

    func applicationWillTerminate(_ notification: Notification) { lifecycle.stop() }
}
