import AppKit

public final class MenuBarController: NSObject {
    private let statusItem: NSStatusItem
    private let lifecycle: ApplicationLifecycle

    public init(lifecycle: ApplicationLifecycle) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.lifecycle = lifecycle
        super.init()
        statusItem.button?.title = "NX-JCE"
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Open Dashboard", action: #selector(openDashboard), keyEquivalent: "o"))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Emergency Stop", action: #selector(stop), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit NX-JCE", action: #selector(quit), keyEquivalent: "q"))
        menu.items.forEach { $0.target = self }
        statusItem.menu = menu
    }

    @objc private func openDashboard() { NSWorkspace.shared.open(lifecycle.serverURL()) }
    @objc private func stop() { lifecycle.engine.emergencyStop() }
    @objc private func quit() { NSApplication.shared.terminate(nil) }
}
