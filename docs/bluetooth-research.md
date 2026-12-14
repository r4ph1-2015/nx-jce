# Bluetooth research — NX-JCE 0.1.0

## Observed Mac

The build machine reports an Apple Bluetooth host controller with an MTK_7932 chipset, Bluetooth Classic and LE-related services, and an active adapter. This verifies that the radio is present and managed by macOS. It does not verify a peripheral role.

## Public API boundary

Apple's public `IOBluetooth` documentation describes `IOBluetoothDevice` as a representation of a **remote** device and documents opening outbound L2CAP/RFCOMM channels. The same framework exposes host-controller inspection and SDP data types. Apple's `CoreBluetooth` `CBPeripheralManager` is a GATT/LE peripheral API: it publishes services in the local GATT database and advertises them to central devices. Neither public surface establishes a supported way for an app to create a Bluetooth Classic HID SDP service and accept the Switch's HID control/interrupt channels as a controller peripheral.

The Switch Pro Controller projects investigated here use Linux BlueZ/DBus or direct Linux Bluetooth stack access. `joycontrol` explicitly depends on Linux Bluetooth behavior and notes pairing through `bluetoothctl`; `SwitchControllerSimulator` describes `nxbt` as doing the Bluetooth Classic HID and Switch protocol work. Those implementations are useful protocol references, but they do not supply a supported macOS transport.

## Protocol work represented in this repository

The controller engine and `ControllerReportEncoder` cover neutral/button/stick/d-pad state and produce a 13-byte input report beginning with report ID `0x30`. This makes state merging, mapping, emergency stop, and report-shape tests possible without pretending that a Bluetooth connection exists.

The missing transport would still need:

- a Switch-compatible Bluetooth Classic HID/SDP peripheral advertisement;
- HID control and interrupt channels;
- Nintendo controller initialization and handshake behavior;
- subcommand replies, SPI/firmware identity responses, keepalive, and connection lifecycle;
- physical pairing and reconnect tests against a real Switch.

## Conclusion

NX-JCE does not disable SIP, install a kernel extension, use private Bluetooth daemon interfaces, or require privileged operations. On this Mac-only, public-API constraint, the safe conclusion for 0.1.0 is: **adapter available; supported Classic HID peripheral emulation unverified/unavailable; Switch pairing not tested**. The UI keeps these states distinct so future transport work cannot accidentally report a fake connection.
