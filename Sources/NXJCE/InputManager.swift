import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

public final class InputManager: @unchecked Sendable {
    private let engine: ControllerEngine
    private var monitors: [Any] = []
    private var pressed: Set<String> = []
    private let lock = NSLock()

    public init(engine: ControllerEngine) { self.engine = engine }

    public func start() {
        let mask: NSEvent.EventTypeMask = [.keyDown, .keyUp, .mouseMoved, .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp, .scrollWheel]
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            self?.handle(event); return event
        }) { monitors.append(local) }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            self?.handle(event)
        }) { monitors.append(global) }
    }

    public func stop() {
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors.removeAll()
        engine.emergencyStop()
    }

    public func accessibilityTrusted() -> Bool { AXIsProcessTrusted() }

    private func handle(_ event: NSEvent) {
        guard engine.snapshot().captureEnabled else { return }
        switch event.type {
        case .keyDown, .keyUp:
            let key = keyName(event)
            if key == "f10", event.type == .keyDown { engine.emergencyStop(); return }
            guard let mapped = KeyboardMapping.defaults[key] else { return }
            if mapped.hasPrefix("left-") || mapped.hasPrefix("right-") { updateStick(mapped: mapped, down: event.type == .keyDown) }
            else { engine.apply(InputEvent(type: "button", name: mapped, value: event.type == .keyDown ? 1 : 0)) }
        case .mouseMoved:
            let state = engine.snapshot()
            guard state.mouseModeEnabled else { return }
            let sensitivity = 0.015
            engine.apply(InputEvent(type: "stick", name: "right", x: (state.rightStick.x + event.deltaX * sensitivity).clamped, y: (state.rightStick.y - event.deltaY * sensitivity).clamped))
        case .leftMouseDown, .leftMouseUp:
            engine.apply(InputEvent(type: "button", name: "a", value: event.type == .leftMouseDown ? 1 : 0))
        case .rightMouseDown, .rightMouseUp:
            engine.apply(InputEvent(type: "button", name: "b", value: event.type == .rightMouseDown ? 1 : 0))
        case .otherMouseDown where event.buttonNumber == 2:
            engine.apply(InputEvent(type: "button", name: "r3", value: 1))
        case .otherMouseUp where event.buttonNumber == 2:
            engine.apply(InputEvent(type: "button", name: "r3", value: 0))
        case .scrollWheel:
            engine.apply(InputEvent(type: "dpad", name: event.scrollingDeltaY > 0 ? "up" : "down"))
        default:
            break
        }
    }

    private func updateStick(mapped: String, down: Bool) {
        let parts = mapped.split(separator: "-")
        guard parts.count == 2 else { return }
        let stick = String(parts[0]), direction = String(parts[1])
        lock.lock()
        let token = mapped
        if down { pressed.insert(token) } else { pressed.remove(token) }
        let active = pressed
        lock.unlock()
        let x = active.contains("\(stick)-left") ? -1.0 : (active.contains("\(stick)-right") ? 1.0 : 0)
        let y = active.contains("\(stick)-up") ? -1.0 : (active.contains("\(stick)-down") ? 1.0 : 0)
        _ = direction
        engine.apply(InputEvent(type: "stick", name: stick, x: x, y: y))
    }

    private func keyName(_ event: NSEvent) -> String {
        if let chars = event.charactersIgnoringModifiers?.lowercased(), !chars.isEmpty { return chars }
        switch event.keyCode { case 36: return "enter"; case 51: return "backspace"; case 53: return "escape"; case 49: return "space"; case 56: return "shift"; default: return "" }
    }
}

private extension Double {
    var clamped: Double { max(-1, min(1, self)) }
}
