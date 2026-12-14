import Foundation
import IOBluetooth

public final class BluetoothManager: NSObject, @unchecked Sendable {
    public let appState: AppStateStore
    private let engine: ControllerEngine
    private var running = false
    private var serviceRecord: IOBluetoothSDPServiceRecord?
    private var controlNotification: IOBluetoothUserNotification?
    private var interruptNotification: IOBluetoothUserNotification?
    private var channels: [ObjectIdentifier: IOBluetoothL2CAPChannel] = [:]
    private var syncResetWorkItem: DispatchWorkItem?

    public init(engine: ControllerEngine, appState: AppStateStore) {
        self.engine = engine
        self.appState = appState
    }

    public func start() {
        guard !running else { return }
        running = true
        appState.refreshBluetooth()
        guard appState.bluetoothSnapshot().adapterAvailable else { return }
        advertiseClassicHID()
    }

    public func stop() {
        running = false
        syncResetWorkItem?.cancel(); syncResetWorkItem = nil
        controlNotification?.unregister(); controlNotification = nil
        interruptNotification?.unregister(); interruptNotification = nil
        channels.values.forEach { _ = $0.close() }
        channels.removeAll()
        if let serviceRecord { _ = serviceRecord.remove() }
        serviceRecord = nil
        appState.updateBluetooth {
            $0.advertising = false
            $0.advertisementStatus = "Stopped"
            $0.connection = $0.adapterAvailable ? .idle : .unavailable
        }
        engine.emergencyStop()
    }

    public func startEmulation() -> String {
        guard appState.bluetoothSnapshot().adapterAvailable else { return "Bluetooth adapter unavailable" }
        advertiseClassicHID()
        return appState.bluetoothSnapshot().advertisementStatus
    }

    public func syncController() -> String {
        guard appState.bluetoothSnapshot().adapterAvailable else { return "Bluetooth adapter unavailable" }
        advertiseClassicHID()
        guard serviceRecord != nil else { return appState.bluetoothSnapshot().advertisementStatus }
        syncResetWorkItem?.cancel()
        appState.updateBluetooth {
            $0.advertising = true
            $0.advertisementStatus = "Sync window active"
            $0.emulationStatus = "Sync requested; waiting for Switch"
            if $0.connection != .connected { $0.connection = .advertising }
        }
        let reset = DispatchWorkItem { [weak self] in
            guard let self, self.running else { return }
            self.appState.updateBluetooth {
                $0.advertisementStatus = "Classic HID SDP service published"
                if $0.connection != .connected { $0.emulationStatus = "Advertising; Switch handshake unverified" }
            }
        }
        syncResetWorkItem = reset
        DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: reset)
        return "Sync window active"
    }

    public func stopEmulation() {
        if running { stop() }
    }

    private func advertiseClassicHID() {
        guard serviceRecord == nil else { return }
        let l2cap = IOBluetoothSDPUUID.uuid16(0x0100)
        let hidp = IOBluetoothSDPUUID.uuid16(0x0011)
        let hid = IOBluetoothSDPUUID.uuid16(0x1124)
        let browse = IOBluetoothSDPUUID.uuid16(0x1002)
        let control: [Any] = [l2cap as Any, UInt16(kBluetoothL2CAPPSMHIDControl)]
        let interrupt: [Any] = [l2cap as Any, UInt16(kBluetoothL2CAPPSMHIDInterrupt)]
        let hidDescriptor = Data([
            0x05, 0x01, 0x09, 0x05, 0xA1, 0x01, 0x85, 0x30,
            0x05, 0x09, 0x19, 0x01, 0x29, 0x10, 0x15, 0x00,
            0x25, 0x01, 0x75, 0x01, 0x95, 0x10, 0x81, 0x02,
            0x05, 0x01, 0x09, 0x30, 0x09, 0x31, 0x09, 0x32,
            0x09, 0x35, 0x15, 0x00, 0x26, 0xFF, 0x0F, 0x75,
            0x0C, 0x95, 0x04, 0x81, 0x02, 0x75, 0x08, 0x95,
            0x05, 0x81, 0x02, 0xC0
        ])
        let service: [String: Any] = [
            "0x0001 ServiceClassIDList": [hid as Any],
            "0x0004 ProtocolDescriptorList": [control, [hidp as Any]],
            "0x0005 BrowseGroupList": [browse as Any],
            "0x0006 LanguageBaseAttributeIDList": [UInt16(0x656E), UInt16(0x006A), UInt16(0x0100)],
            "0x0009 BluetoothProfileDescriptorList": [[hid as Any, UInt16(0x0111)] as [Any]],
            "0x000D AdditionalProtocolDescriptorLists": [[interrupt, [hidp as Any]]],
            "0x0100 ServiceName": "NX-JCE Pro Controller",
            "0x0201 HIDParserVersion": UInt16(0x0111),
            "0x0202 HIDDeviceSubclass": UInt8(0x08),
            "0x0203 HIDCountryCode": UInt8(0x00),
            "0x0204 HIDVirtualCable": true,
            "0x0205 HIDReconnectInitiate": true,
            "0x0206 HIDDescriptorList": [[UInt8(0x22), String(decoding: hidDescriptor, as: UTF8.self)] as [Any]],
            "0x0207 HIDLANGIDBaseList": [[UInt16(0x0409), UInt16(0x0100)] as [Any]],
            "0x0208 HIDSDPDisable": false,
            "0x0209 HIDBatteryPower": true,
            "0x020A HIDRemoteWake": true,
            "0x020C HIDSupervisionTimeout": UInt16(0x1F40),
            "0x020D HIDNormallyConnectable": true,
            "0x020E HIDBootDevice": false,
            "LocalAttributes": ["Persistent": false]
        ]

        guard let record = IOBluetoothSDPServiceRecord.publishedServiceRecord(with: service) else {
            appState.updateBluetooth {
                $0.advertising = false
                $0.advertisementStatus = "Failed to publish Classic HID SDP service"
                $0.emulationStatus = "Publish failed"
                $0.connection = .idle
            }
            return
        }
        serviceRecord = record
        controlNotification = IOBluetoothL2CAPChannel.register(
            forChannelOpenNotifications: self,
            selector: #selector(channelOpened(_:channel:)),
            withPSM: BluetoothL2CAPPSM(kBluetoothL2CAPPSMHIDControl),
            direction: kIOBluetoothUserNotificationChannelDirectionIncoming
        )
        interruptNotification = IOBluetoothL2CAPChannel.register(
            forChannelOpenNotifications: self,
            selector: #selector(channelOpened(_:channel:)),
            withPSM: BluetoothL2CAPPSM(kBluetoothL2CAPPSMHIDInterrupt),
            direction: kIOBluetoothUserNotificationChannelDirectionIncoming
        )
        appState.updateBluetooth {
            $0.peripheralSupported = true
            $0.advertising = true
            $0.advertisementStatus = "Classic HID SDP service published"
            $0.emulationStatus = "Advertising; Switch handshake unverified"
            $0.connection = .advertising
            $0.note = "Temporary Classic HID service is published through public IOBluetooth APIs. Physical Switch pairing and Nintendo handshake remain unverified."
        }
        NSLog("NX-JCE Classic HID SDP service published")
    }

    @objc private func channelOpened(_ notification: IOBluetoothUserNotification, channel: IOBluetoothL2CAPChannel) {
        guard running else { _ = channel.close(); return }
        channels[ObjectIdentifier(channel)] = channel
        _ = channel.setDelegate(self)
        appState.updateBluetooth {
            $0.connection = .connected
            $0.emulationStatus = "Switch L2CAP channel opened; protocol unverified"
        }
        NSLog("NX-JCE incoming HID L2CAP channel opened PSM %u", channel.psm)
    }

    @objc private func channelClosed(_ channel: IOBluetoothL2CAPChannel) {
        channels.removeValue(forKey: ObjectIdentifier(channel))
        guard channels.isEmpty else { return }
        appState.updateBluetooth {
            $0.connection = $0.advertising ? .advertising : .idle
            $0.emulationStatus = $0.advertising ? "Advertising; Switch handshake unverified" : "Idle"
        }
    }

    public func l2capChannelClosed(_ channel: IOBluetoothL2CAPChannel) { channelClosed(channel) }
}
