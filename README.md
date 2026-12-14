# IMPORTANT — macOS Installation Instructions

NX-JCE is distributed as an ad-hoc signed, non-notarized macOS application. macOS may show a Gatekeeper warning because this build is not signed with an Apple Developer ID and has not been notarized. In the DMG, drag `NX-JCE.app` to Applications, then launch it. If a trusted download is still blocked, remove the quarantine attribute only after verifying the source:

```sh
xattr -dr com.apple.quarantine ~/Applications/NX-JCE.app
```

This command should only be used when the downloaded application is trusted.

## Overview

NX-JCE (Nintendo Switch Controller Emulator) is a native Apple Silicon macOS app with a locally hosted React control center. The Mac owns the controller state engine, keyboard and mouse processing, local HTTP/WebSocket server, report encoder, diagnostics, and Bluetooth capability checks. The browser is only a local UI; it is not a second backend.

## Architecture

`NX-JCE.app` runs the Swift 6 backend and binds its web server exclusively to `127.0.0.1:8765`. The frontend is bundled into the app. A central controller engine merges virtual-controller, keyboard, mouse, and future device events. A report encoder produces the Switch Pro-style 0x30 input report shape for testing and a transport abstraction is intentionally kept separate.

## Features

- Dark local dashboard with separate backend, adapter, emulation, and Switch connection statuses.
- Controller preview, keyboard mapping, mouse-aim tuning UI, profiles, diagnostics, and settings pages.
- WebSocket state updates and local-only session tokens.
- Keyboard capture with configurable default mapping, emergency stop on F10, and safe release on shutdown.
- Mouse-to-right-stick mode, click mappings, scroll D-pad input, and input capture gating.
- ARM64 `.app`, ad-hoc signing, and DMG packaging scripts.

## System requirements

- Apple Silicon Mac running macOS 13 or later.
- Swift 6 compiler and macOS SDK for building; Xcode is not required.
- Node.js/npm only for building the frontend; they are not required after installation.
- Accessibility/Input Monitoring permission if global keyboard or mouse capture is enabled.

## Installation

Use the release DMG or build locally:

```sh
./scripts/package.sh
open dist/NX-JCE-0.1.0-macos-arm64.dmg
```

For a user-local source install:

```sh
./scripts/install.sh
open ~/Applications/NX-JCE.app
```

No administrator password is required for the user-local install.

## Permissions

Enable NX-JCE under System Settings → Privacy & Security → Accessibility and/or Input Monitoring only when you want global capture. Capture is disabled by default, and the native layer ignores input while it is disabled. Browser-focused virtual-controller input works without global capture.

## Bluetooth compatibility and controller pairing

The built-in adapter is inspected through the public IOBluetooth host-controller API. NX-JCE now publishes a transient Classic HID SDP record and registers public L2CAP incoming-channel notifications when the app starts. Nintendo Switch Pro emulation still requires the expected initialization, pairing/connection handling, keepalive, and report exchange, so this build reports advertisement separately from a verified Switch connection.

The app therefore reports the adapter, peripheral-emulation capability, advertising, pairing, and Switch connection as separate states. Use **Sync controller** on the Dashboard to open a 20-second pairing window, then put Switch 1 in Controllers → Change Grip/Order. It never presents an unavailable transport as connected. Physical Nintendo Switch pairing is **not tested in this build** and must not be inferred from the adapter being present. See `docs/bluetooth-research.md` for the investigation and known limits.

## Keyboard mappings

The default US layout is W/A/S/D → left stick, arrow keys → right stick, J/K/U/I → A/B/X/Y, Q/E → L/R, 1/3 → ZL/ZR, Space/Left Shift → L3/R3, Enter/Backspace/Escape → +/−/HOME. The engine is structured for QWERTY US/UK, QWERTZ German/Swiss, AZERTY French, and custom profiles; the UI exposes profile and import/export entry points.

## Mouse mappings

Mouse movement can drive the right stick. Left click maps to A, right click to B, middle click to R3, and scroll up/down to D-pad up/down. Sensitivity, scaling, deadzone, smoothing, acceleration, inversion, and aim mode belong to the profile layer; the UI provides the local tuning surface while the native engine remains the authority.

## Configuration and logs

The intended user data directory is `~/Library/Application Support/NX-JCE/`. The current release keeps safety-sensitive runtime state in memory and does not create a remote configuration service. Logs are local to the app process and should be extended into this directory as the transport matures.

## Troubleshooting

- If the app is blocked, confirm the source and follow the quarantine command above.
- If global input is inactive, grant Accessibility/Input Monitoring permission and restart NX-JCE.
- If the dashboard is offline, quit and relaunch the app; the local server should be at `http://127.0.0.1:8765`.
- An available adapter and a published SDP record do not prove that the Switch can discover, pair with, or complete the Nintendo controller handshake. Treat the Diagnostics page as authoritative for each separate capability.

## Build instructions

```sh
swift test
./scripts/build.sh
./scripts/package.sh
```

`build.sh` builds and type-checks the React frontend, compiles the Swift backend for arm64, assembles the app bundle, ad-hoc signs it with `codesign --force --deep --sign -`, and verifies the signature. The DMG is explicitly **not notarized**.

## Known limitations

The Mac-only Bluetooth Classic HID peripheral transport is experimental. The app can publish the HID SDP record and receive incoming L2CAP channel-open notifications using public IOBluetooth APIs, but Nintendo-specific protocol behavior and physical Switch pairing remain unverified. No Raspberry Pi, ESP32, Arduino, bridge computer, external Bluetooth adapter, or external server is required or silently substituted.

## License

MIT. The Nintendo Switch and Pro Controller are trademarks of Nintendo. NX-JCE is an independent research and development project.
