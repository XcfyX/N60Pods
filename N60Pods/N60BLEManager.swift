import Foundation
import CoreBluetooth
import Combine

@MainActor
final class N60BLEManager: NSObject, ObservableObject {
    static let shared = N60BLEManager()

    enum ConnectionState: Equatable {
        case bluetoothOff
        case disconnected
        case scanning
        case connecting
        case connected

        var title: String {
            switch self {
            case .bluetoothOff: return "蓝牙未开启"
            case .disconnected: return "未连接"
            case .scanning: return "正在扫描 QCY N60..."
            case .connecting: return "正在连接..."
            case .connected: return "已连接"
            }
        }
    }

    @Published var connectionState: ConnectionState = .disconnected
    @Published var deviceName: String = N60SharedState.shared.deviceName
    @Published var modeState: N60Protocol.ModeState = N60SharedState.shared.modeState
    @Published var batteryState: N60Protocol.BatteryState = N60SharedState.shared.batteryState
    @Published var wearDetectionEnabled: Bool?
    @Published var logs: [String] = []

    private var centralManager: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var writeChar: CBCharacteristic?
    private var notifyChar: CBCharacteristic?
    private var batteryChar: CBCharacteristic?

    private var pendingCommand: N60Protocol.ModeState?
    private var readyContinuations: [CheckedContinuation<Bool, Never>] = []

    private override init() {
        super.init()
        centralManager = CBCentralManager(delegate: self, queue: .main)
    }

    private func appendLog(_ message: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        let entry = "[\(formatter.string(from: Date()))] \(message)"
        logs.insert(entry, at: 0)
        if logs.count > 80 {
            logs.removeLast(logs.count - 80)
        }
    }

    func startAutoConnect() {
        guard centralManager.state == .poweredOn else {
            connectionState = .bluetoothOff
            appendLog("Bluetooth is not powered on")
            return
        }

        if let p = peripheral, p.state == .connected, writeChar != nil {
            connectionState = .connected
            return
        }

        // 1. Check already-connected BLE peripherals exposing A001
        let connected = centralManager.retrieveConnectedPeripherals(withServices: [N60Protocol.serviceUUID])
        if let existing = connected.first {
            appendLog("Found connected A001 peripheral: \(existing.name ?? existing.identifier.uuidString)")
            connect(to: existing)
            return
        }

        // 2. Try saved peripheral UUID directly
        if let savedUUID = N60SharedState.shared.savedPeripheralUUID {
            let known = centralManager.retrievePeripherals(withIdentifiers: [savedUUID])
            if let existing = known.first {
                appendLog("Reconnecting saved UUID: \(savedUUID.uuidString.prefix(8))...")
                connect(to: existing)
                // Also start a fallback scan in case peripheral needs advertisement discovery
                startScan(clearCurrent: false)
                return
            }
        }

        // 3. Full BLE scan for QCY advertisements
        startScan(clearCurrent: true)
    }

    func startScan(clearCurrent: Bool = true) {
        guard centralManager.state == .poweredOn else {
            connectionState = .bluetoothOff
            return
        }
        if clearCurrent {
            connectionState = .scanning
        }
        appendLog("Scanning for QCY N60 (A001 / 0x521C)...")
        centralManager.scanForPeripherals(
            withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )

        Task {
            try? await Task.sleep(nanoseconds: 12_000_000_000)
            if self.connectionState == .scanning {
                self.centralManager.stopScan()
                self.connectionState = .disconnected
                self.appendLog("Scan timeout. Open case or ensure iPhone Bluetooth is connected.")
                self.resolveReadyWaiters(false)
            }
        }
    }

    func disconnect() {
        centralManager.stopScan()
        if let p = peripheral {
            centralManager.cancelPeripheralConnection(p)
        }
        writeChar = nil
        notifyChar = nil
        batteryChar = nil
        connectionState = .disconnected
        N60SharedState.shared.isConnected = false
    }

    private func connect(to target: CBPeripheral) {
        centralManager.stopScan()
        peripheral = target
        target.delegate = self
        connectionState = .connecting
        centralManager.connect(target, options: nil)
    }

    func setMode(_ mode: N60Protocol.ModeState) {
        modeState = mode
        N60SharedState.shared.modeState = mode

        guard let p = peripheral, let w = writeChar, p.state == .connected else {
            pendingCommand = mode
            appendLog("Not connected yet; queuing mode \(mode.displayTitle) and reconnecting...")
            startAutoConnect()
            return
        }

        let cmd = mode.commandData
        appendLog("TX 1001: \(N60Protocol.hexString(cmd)) (\(mode.displayTitle))")
        p.writeValue(cmd, for: w, type: .withResponse)
    }

    func refreshStatus() {
        guard let p = peripheral, p.state == .connected else {
            startAutoConnect()
            return
        }
        if let b = batteryChar {
            p.readValue(for: b)
        }
        if let n = notifyChar {
            p.readValue(for: n)
        }
    }

    /// Used by App Intents / Control Center / Siri to connect (if needed) and apply a mode cleanly.
    func sendModeAsync(_ mode: N60Protocol.ModeState, timeoutSeconds: Double = 6.0) async -> Bool {
        if let p = peripheral, p.state == .connected, writeChar != nil {
            setMode(mode)
            try? await Task.sleep(nanoseconds: 350_000_000)
            return true
        }

        pendingCommand = mode
        startAutoConnect()

        let isReady = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            readyContinuations.append(continuation)
            Task {
                try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
                self.resolveReadyWaiters(false)
            }
        }

        if isReady {
            try? await Task.sleep(nanoseconds: 350_000_000)
        }
        return isReady
    }

    private func resolveReadyWaiters(_ success: Bool) {
        guard !readyContinuations.isEmpty else { return }
        let waiters = readyContinuations
        readyContinuations.removeAll()
        for c in waiters {
            c.resume(returning: success)
        }
    }
}

extension N60BLEManager: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        Task { @MainActor in
            switch central.state {
            case .poweredOn:
                appendLog("Bluetooth powered on")
                startAutoConnect()
            case .poweredOff:
                connectionState = .bluetoothOff
                N60SharedState.shared.isConnected = false
                resolveReadyWaiters(false)
            default:
                connectionState = .disconnected
            }
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let name = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? ""
        let serviceUUIDs = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []
        let mfgData = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data

        var matchesCompanyID = false
        if let mfg = mfgData, mfg.count >= 2 {
            let companyID = UInt16(mfg[0]) | (UInt16(mfg[1]) << 8)
            matchesCompanyID = N60Protocol.qcyCompanyIDs.contains(companyID)
        }

        let matchesService = serviceUUIDs.contains(N60Protocol.serviceUUID)
        let matchesName = name.localizedCaseInsensitiveContains("QCY") || name.localizedCaseInsensitiveContains("N60")

        guard matchesCompanyID || matchesService || matchesName else { return }

        Task { @MainActor in
            appendLog("Discovered \(name.isEmpty ? "QCY BLE" : name) RSSI=\(RSSI)")
            if !name.isEmpty {
                deviceName = name
                N60SharedState.shared.deviceName = name
            }
            connect(to: peripheral)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        Task { @MainActor in
            appendLog("Connected to \(peripheral.name ?? peripheral.identifier.uuidString)")
            N60SharedState.shared.savedPeripheralUUID = peripheral.identifier
            if let name = peripheral.name, !name.isEmpty {
                deviceName = name
                N60SharedState.shared.deviceName = name
            }
            peripheral.discoverServices([N60Protocol.serviceUUID])
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            appendLog("Connect failed: \(error?.localizedDescription ?? "unknown")")
            connectionState = .disconnected
            N60SharedState.shared.isConnected = false
            resolveReadyWaiters(false)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            appendLog("Disconnected: \(error?.localizedDescription ?? "normal")")
            writeChar = nil
            notifyChar = nil
            batteryChar = nil
            connectionState = .disconnected
            N60SharedState.shared.isConnected = false
            resolveReadyWaiters(false)
        }
    }
}

extension N60BLEManager: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        Task { @MainActor in
            if let error = error {
                appendLog("Service discovery error: \(error.localizedDescription)")
                return
            }
            guard let services = peripheral.services else { return }
            for service in services where service.uuid == N60Protocol.serviceUUID {
                appendLog("Found service A001, discovering characteristics...")
                peripheral.discoverCharacteristics(
                    [N60Protocol.writeCharUUID, N60Protocol.notifyCharUUID, N60Protocol.batteryCharUUID],
                    for: service
                )
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        Task { @MainActor in
            if let error = error {
                appendLog("Characteristic discovery error: \(error.localizedDescription)")
                return
            }
            guard let chars = service.characteristics else { return }
            for c in chars {
                switch c.uuid {
                case N60Protocol.writeCharUUID:
                    writeChar = c
                case N60Protocol.notifyCharUUID:
                    notifyChar = c
                    peripheral.setNotifyValue(true, for: c)
                    peripheral.readValue(for: c)
                case N60Protocol.batteryCharUUID:
                    batteryChar = c
                    peripheral.setNotifyValue(true, for: c)
                    peripheral.readValue(for: c)
                default:
                    break
                }
            }

            if writeChar != nil {
                connectionState = .connected
                N60SharedState.shared.isConnected = true
                appendLog("N60 GATT ready (1001/1002/0008)")

                if let queued = pendingCommand {
                    pendingCommand = nil
                    setMode(queued)
                }
                resolveReadyWaiters(true)
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let data = characteristic.value, error == nil else { return }
        Task { @MainActor in
            let hex = N60Protocol.hexString(data)
            switch characteristic.uuid {
            case N60Protocol.batteryCharUUID:
                appendLog("RX 0008: \(hex)")
                if let parsed = N60Protocol.BatteryState.parse(from: data) {
                    batteryState = parsed
                    N60SharedState.shared.batteryState = parsed
                }
            case N60Protocol.notifyCharUUID:
                appendLog("RX 1002: \(hex)")
                let snapshot = N60Protocol.parseTLVResponse(data)
                if let m = snapshot.mode {
                    modeState = m
                    N60SharedState.shared.modeState = m
                }
                if let wear = snapshot.wearDetection {
                    wearDetectionEnabled = wear
                }
            default:
                break
            }
        }
    }
}
