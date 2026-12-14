import Foundation

public enum ControllerReportEncoder {
    private static let buttonBits: [String: UInt16] = [
        "y": 1 << 0, "x": 1 << 1, "b": 1 << 2, "a": 1 << 3,
        "r": 1 << 6, "zr": 1 << 7, "minus": 1 << 8, "plus": 1 << 9,
        "r3": 1 << 10, "home": 1 << 12, "capture": 1 << 13,
        "l": 1 << 14, "zl": 1 << 15
    ]

    public static func encode(_ state: ControllerState, timer: UInt8 = 0) -> Data {
        var report = Array(repeating: UInt8(0), count: 13)
        report[0] = 0x30
        report[1] = timer
        var buttons: UInt16 = 0
        for button in state.buttons { buttons |= buttonBits[button] ?? 0 }
        report[3] = UInt8(buttons & 0xff)
        report[4] = UInt8(buttons >> 8)
        report[5] = hatValue(state.dpad)
        encodeStick(state.leftStick, into: &report, offset: 6)
        encodeStick(state.rightStick, into: &report, offset: 9)
        return Data(report)
    }

    private static func hatValue(_ value: String) -> UInt8 {
        switch value {
        case "up": return 0
        case "up-right": return 1
        case "right": return 2
        case "down-right": return 3
        case "down": return 4
        case "down-left": return 5
        case "left": return 6
        case "up-left": return 7
        default: return 8
        }
    }

    private static func encodeStick(_ stick: StickState, into report: inout [UInt8], offset: Int) {
        let x = UInt16(max(0, min(4095, Int((stick.x + 1) * 2047.5))))
        let y = UInt16(max(0, min(4095, Int((1 - stick.y) * 2047.5))))
        report[offset] = UInt8(x & 0xff)
        report[offset + 1] = UInt8(((x >> 8) & 0x0f) | ((y & 0x0f) << 4))
        report[offset + 2] = UInt8(y >> 4)
    }
}

public struct ProControllerProtocol {
    public static let inputReportID: UInt8 = 0x30
    public static let subcommandReportID: UInt8 = 0x01

    public static func neutralReport() -> Data {
        ControllerReportEncoder.encode(ControllerState())
    }
}
