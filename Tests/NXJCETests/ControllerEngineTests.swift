import Foundation
import NXJCE

@main
struct NXJCETestRunner {
    static func main() {
        let tests: [(String, () throws -> Void)] = [
            ("button press and release", testButtonPressAndRelease),
            ("emergency stop neutralizes all inputs", testEmergencyStopNeutralizesAllInputs),
            ("report encoder has Switch input report shape", testReportEncoderHasSwitchInputReportShape),
            ("stick values are clamped", testStickValuesAreClamped)
        ]
        var failures = 0
        for (name, test) in tests {
            do { try test(); print("PASS  \(name)") }
            catch { failures += 1; print("FAIL  \(name): \(error)") }
        }
        print("\n\(tests.count - failures)/\(tests.count) tests passed")
        exit(failures == 0 ? 0 : 1)
    }

    static func testButtonPressAndRelease() throws {
        let engine = ControllerEngine()
        engine.apply(InputEvent(type: "button", name: "a", value: 1))
        try expect(engine.snapshot().buttons.contains("a"), "A was not pressed")
        engine.apply(InputEvent(type: "button", name: "a", value: 0))
        try expect(!engine.snapshot().buttons.contains("a"), "A was not released")
    }

    static func testEmergencyStopNeutralizesAllInputs() throws {
        let engine = ControllerEngine()
        engine.apply(InputEvent(type: "button", name: "zr", value: 1))
        engine.apply(InputEvent(type: "stick", name: "right", x: 1, y: -1))
        engine.emergencyStop()
        let state = engine.snapshot()
        try expect(state.buttons.isEmpty, "buttons were not released")
        try expect(state.dpad == "center", "d-pad was not centered")
        try expect(state.leftStick == StickState() && state.rightStick == StickState(), "sticks were not centered")
    }

    static func testReportEncoderHasSwitchInputReportShape() throws {
        let state = ControllerState()
        let report = ControllerReportEncoder.encode(state)
        try expect(report.count == 13, "unexpected report length")
        try expect(report.first == 0x30, "unexpected report id")
        try expect(report[5] == 8, "neutral d-pad is not centered")
    }

    static func testStickValuesAreClamped() throws {
        var state = ControllerState()
        state.leftStick = StickState(x: 4, y: -4)
        try expect(state.leftStick.x == 1, "x was not clamped")
        try expect(state.leftStick.y == -1, "y was not clamped")
    }

    static func expect(_ condition: Bool, _ message: String) throws {
        if !condition { throw TestFailure(message) }
    }
}

struct TestFailure: Error, CustomStringConvertible {
    let message: String
    init(_ message: String) { self.message = message }
    var description: String { message }
}
