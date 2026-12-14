# Bluetooth research — NX-JCE 0.1.0

## Observed Mac

The build machine reports an Apple Bluetooth host controller with an MTK_7932 chipset, Bluetooth Classic and LE-related services, and an active adapter. This verifies that the radio is present and managed by macOS. It does not verify a peripheral role.

## Public API boundary

Apple's public `IOBluetooth` documentation exposes `IOBluetoothSDPServiceRecord.publishedServiceRecord(with:)` for adding a transient service to the local SDP server, and `IOBluetoothL2CAPChannel` exposes incoming channel-open notifications. NX-JCE uses those APIs to publish a HID service record with the HID control and interrupt PSMs and to observe incoming channels. This establishes a public API path for the advertisement boundary, not Nintendo compatibility. Apple's `CoreBluetooth` `CBPeripheralManager` remains a separate GATT/LE peripheral API.

The Switch Pro Controller projects investigated here use Linux BlueZ/DBus or direct Linux Bluetooth stack access. `joycontrol` explicitly depends on Linux Bluetooth behavior and notes pairing through `bluetoothctl`; `SwitchControllerSimulator` describes `nxbt` as doing the Bluetooth Classic HID and Switch protocol work. Those implementations are useful protocol references, but they do not supply a supported macOS transport.

## Protocol work represented in this repository

The controller engine and `ControllerReportEncoder` cover neutral/button/stick/d-pad state and produce a 13-byte input report beginning with report ID `0x30`. This makes state merging, mapping, emergency stop, and report-shape tests possible without pretending that a Bluetooth connection exists.

The remaining transport work still needs:

- a Switch-compatible Bluetooth Classic HID/SDP peripheral advertisement;
- HID control and interrupt channels;
- Nintendo controller initialization and handshake behavior;
- subcommand replies, SPI/firmware identity responses, keepalive, and connection lifecycle;
- physical pairing and reconnect tests against a real Switch.

## Current implementation and limits

NX-JCE does not disable SIP, install a kernel extension, use private Bluetooth daemon interfaces, or require privileged operations. On this Mac-only, public-API constraint, the current conclusion is: **adapter available; transient Classic HID SDP service published; Switch discovery, pairing, and Nintendo handshake not tested**. The current Mac reports Bluetooth discoverability as off, and macOS does not expose a supported discoverability toggle in the public host-controller API used here. The UI keeps advertisement, L2CAP channel state, pairing, and Switch connection distinct so a published record cannot be mistaken for a working controller.
