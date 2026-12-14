import Foundation

public struct StickState: Codable, Equatable {
    public var x: Double
    public var y: Double

    public init(x: Double = 0, y: Double = 0) {
        self.x = max(-1, min(1, x))
        self.y = max(-1, min(1, y))
    }
}

public struct ControllerState: Codable, Equatable {
    public var buttons: Set<String> = []
    public var dpad: String = "center"
    public var leftStick = StickState()
    public var rightStick = StickState()
    public var captureEnabled = false
    public var mouseModeEnabled = false
    public var activeProfile = "Default"
    public var sequence: UInt64 = 0
    public var lastInputAt: Date?

    public init() {}
}

public struct InputEvent: Codable {
    public let type: String
    public let name: String?
    public let value: Double?
    public let x: Double?
    public let y: Double?

    public init(type: String, name: String? = nil, value: Double? = nil, x: Double? = nil, y: Double? = nil) {
        self.type = type
        self.name = name
        self.value = value
        self.x = x
        self.y = y
    }
}

public final class ControllerEngine: @unchecked Sendable {
    private let lock = NSLock()
    private var state = ControllerState()
    private var observers: [(ControllerState) -> Void] = []

    public init() {}

    public func snapshot() -> ControllerState {
        lock.lock(); defer { lock.unlock() }
        return state
    }

    public func observe(_ observer: @escaping (ControllerState) -> Void) {
        lock.lock()
        observers.append(observer)
        let current = state
        lock.unlock()
        observer(current)
    }

    public func setCapture(_ enabled: Bool) {
        update { $0.captureEnabled = enabled }
    }

    public func setMouseMode(_ enabled: Bool) {
        update { $0.mouseModeEnabled = enabled }
    }

    public func setProfile(_ profile: String) {
        update { $0.activeProfile = profile }
    }

    public func apply(_ event: InputEvent) {
        update { state in
            switch event.type {
            case "button":
                guard let name = event.name else { return }
                if event.value ?? 0 > 0 { state.buttons.insert(name) }
                else { state.buttons.remove(name) }
            case "dpad":
                state.dpad = event.name ?? "center"
            case "stick":
                guard let name = event.name else { return }
                let stick = StickState(x: event.x ?? 0, y: event.y ?? 0)
                if name == "left" { state.leftStick = stick }
                if name == "right" { state.rightStick = stick }
            default:
                break
            }
        }
    }

    public func emergencyStop() {
        update { state in
            state.buttons.removeAll()
            state.dpad = "center"
            state.leftStick = StickState()
            state.rightStick = StickState()
        }
    }

    private func update(_ body: (inout ControllerState) -> Void) {
        lock.lock()
        body(&state)
        state.sequence &+= 1
        state.lastInputAt = Date()
        let current = state
        let callbacks = observers
        lock.unlock()
        callbacks.forEach { $0(current) }
    }
}

public enum KeyboardMapping {
    public static let defaults: [String: String] = [
        "w": "left-up", "a": "left-left", "s": "left-down", "d": "left-right",
        "up": "right-up", "down": "right-down", "left": "right-left", "right": "right-right",
        "j": "a", "k": "b", "u": "x", "i": "y", "q": "l", "e": "r",
        "1": "zl", "3": "zr", "space": "l3", "shift": "r3", "enter": "plus",
        "backspace": "minus", "escape": "home"
    ]
}
