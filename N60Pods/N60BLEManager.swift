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
    @Published var wearDetectionEnabled: Bool = N60SharedState.shared.wearDetection
    @Published var promptVolume: Int = N60SharedState.shared.promptVolume
    @Published var promptVolumeMax: Int = 15
    @Published var channelBalance: Int = N60SharedState.shared.channelBalance
    @Published var isConversationMode: Bool = N60SharedState.shared.isConversationMode
    @Published var currentRSSI: Int?
    @Published var logs: [String] = []

    /// Hooks observed by main-app smart services (Live Activity, Find My, Low-Battery alerts)
    var onStateChanged: (() -> Void)?
    var onBatteryUpdated: ((N60Protocol.BatteryState) -> Void)?
    var onDisconnected: (() -> Void)?

    private var centralManager: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var writeChar: CBCharacteristic?
    private var notifyChar: CBCharacteristic?
    private var batteryChar: CBCharacteristic?

    private var pendingCommand: N60Protocol.ModeState?
    private var readyContinuations: [CheckedContinuation<Bool, Never>] = []
    private var rssiTimer: Timer?
    private var hasReceivedInitialSnapshot = false

    private override init() {
        super.init()
        centralManager = CBCentralManager(delegate: self, queue: .main)
    }

    func appendLog(_ message: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        let entry = "[\(formatter.string(from: Date()))] \(message)"
        logs.insert(entry, at: 0)
        if logs.count > 100 {
            logs.removeLast(logs.count - 100)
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

        let connected = centralManager.retrieveConnectedPeripherals(withServices: [N60Protocol.serviceUUID])
        if let existing = connected.first {
            appendLog("Found connected A001 peripheral: \(existing.name ?? existing.identifier.uuidString)")
            connect(to: existing)
            return
        }

        if let savedUUID = N60SharedState.shared.savedPeripheralUUID {
            let known = centralManager.retrievePeripherals(withIdentifiers: [savedUUID])
            if let existing = known.first {
                appendLog("Reconnecting saved UUID: \(savedUUID.uuidString.prefix(8))...")
                connect(to: existing)
                startScan(clearCurrent: false)
                return
            }
        }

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
        stopRSSIPolling()
        centralManager.stopScan()
        if let p = peripheral {
            centralManager.cancelPeripheralConnection(p)
        }
        writeChar = nil
        notifyChar = nil
        batteryChar = nil
        currentRSSI = nil
        connectionState = .disconnected
        N60SharedState.shared.isConnected = false
        onStateChanged?()
    }

    private func connect(to target: CBPeripheral) {
        centralManager.stopScan()
        peripheral = target
        target.delegate = self
        connectionState = .connecting
        centralManager.connect(target, options: nil)
    }

    // MARK: - Mode Control

    func setMode(_ mode: N60Protocol.ModeState, playSound: Bool = true) {
        let modeChanged = (mode.mainMode != modeState.mainMode)
        modeState = mode
        N60SharedState.shared.modeState = mode

        if mode != .transparencyVocal && isConversationMode {
            isConversationMode = false
            N60SharedState.shared.isConversationMode = false
        }

        if playSound && modeChanged {
            N60SoundEngine.shared.playModeCue(for: mode.mainMode)
        }

        onStateChanged?()

        guard let p = peripheral, let w = writeChar, p.state == .connected else {
            pendingCommand = mode
            appendLog("Not connected yet; queuing mode \(mode.displayTitle) and reconnecting...")
            startAutoConnect()
            return
        }

        let cmd = mode.commandData
        appendLog("TX 1001: \(N60Protocol.hexString(cmd)) (\(mode.displayTitle))")
        p.writeValue(cmd, for: w, type: .withResponse)

        // Read back 0x17 after 300ms to confirm the firmware actually applied the mode
        Task {
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard let p2 = self.peripheral, let w2 = self.writeChar, p2.state == .connected else { return }
            let query = N60Protocol.queryANCCommand()
            p2.writeValue(query, for: w2, type: .withResponse)
        }
    }

    /// One-tap Conversation / Coffee mode: pauses media + switches to Vocal Boost Transparency;
    /// second tap restores previous mode + resumes media.
    func toggleConversationMode() async -> Bool {
        if isConversationMode {
            let restore = N60SharedState.shared.modeBeforeConversation ?? .ancAdaptive
            isConversationMode = false
            N60SharedState.shared.isConversationMode = false
            N60SharedState.shared.modeBeforeConversation = nil
            let ok = await sendModeAsync(restore)
            N60SoundEngine.shared.resumeOtherMediaAudio()
            onStateChanged?()
            return ok
        } else {
            N60SharedState.shared.modeBeforeConversation = modeState
            isConversationMode = true
            N60SharedState.shared.isConversationMode = true
            N60SoundEngine.shared.pauseOtherMediaAudio()
            let ok = await sendModeAsync(.transparencyVocal)
            onStateChanged?()
            return ok
        }
    }

    // MARK: - Hardware Settings Commands (0x1D / 0x2C / 0x16)

    func setPromptVolume(_ level: Int) {
        let clamped = max(0, min(promptVolumeMax, level))
        promptVolume = clamped
        N60SharedState.shared.promptVolume = clamped

        guard let p = peripheral, let w = writeChar, p.state == .connected else {
            appendLog("Cannot write 0x1D: not connected")
            return
        }
        let cmd = N60Protocol.setPromptVolumeCommand(clamped)
        appendLog("TX 1001 (0x1D vol=\(clamped)): \(N60Protocol.hexString(cmd))")
        p.writeValue(cmd, for: w, type: .withResponse)

        // Read back after 350ms to verify exact firmware-accepted value
        Task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard let p2 = self.peripheral, let w2 = self.writeChar, p2.state == .connected else { return }
            let query = N60Protocol.queryPromptVolumeCommand()
            self.appendLog("TX 1001 (query 0x1D): \(N60Protocol.hexString(query))")
            p2.writeValue(query, for: w2, type: .withResponse)
        }
    }

    func setWearDetection(_ enabled: Bool) {
        wearDetectionEnabled = enabled
        N60SharedState.shared.wearDetection = enabled

        guard let p = peripheral, let w = writeChar, p.state == .connected else {
            appendLog("Cannot write 0x2C: not connected")
            return
        }
        let cmd = N60Protocol.setWearDetectionCommand(enabled: enabled)
        appendLog("TX 1001 (0x2C wear=\(enabled)): \(N60Protocol.hexString(cmd))")
        p.writeValue(cmd, for: w, type: .withResponse)

        Task {
            try? await Task.sleep(nanoseconds: 220_000_000)
            guard let p2 = self.peripheral, let w2 = self.writeChar, p2.state == .connected else { return }
            p2.writeValue(N60Protocol.queryWearDetectionCommand(), for: w2, type: .withResponse)
        }
    }

    func setChannelBalance(_ balance: Int) {
        let clamped = max(0, min(100, balance))
        channelBalance = clamped
        N60SharedState.shared.channelBalance = clamped

        guard let p = peripheral, let w = writeChar, p.state == .connected else {
            appendLog("Cannot write 0x16: not connected")
            return
        }
        let cmd = N60Protocol.setChannelBalanceCommand(clamped)
        appendLog("TX 1001 (0x16 balance=\(clamped)): \(N60Protocol.hexString(cmd))")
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
        p.readRSSI()
    }

    // MARK: - Indoor RSSI Radar Polling

    func startRSSIPolling() {
        stopRSSIPolling()
        peripheral?.readRSSI()
        rssiTimer = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self = self,
                      let p = self.peripheral,
                      p.state == .connected else { return }
                p.readRSSI()
            }
        }
    }

    func stopRSSIPolling() {
        rssiTimer?.invalidate()
        rssiTimer = nil
    }

    /// Used by App Intents / Control Center / Live Activity / Siri to connect (if needed) and apply a mode cleanly.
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
                onStateChanged?()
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
            currentRSSI = RSSI.intValue
            if !name.isEmpty {
                deviceName = name
                N60SharedState.shared.deviceName = name
            }
            connect(to: peripheral)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        Task { @MainActor in
            hasReceivedInitialSnapshot = false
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
            onStateChanged?()
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            appendLog("Disconnected: \(error?.localizedDescription ?? "normal")")
            stopRSSIPolling()
            writeChar = nil
            notifyChar = nil
            batteryChar = nil
            currentRSSI = nil
            connectionState = .disconnected
            N60SharedState.shared.isConnected = false
            resolveReadyWaiters(false)
            onDisconnected?()
            onStateChanged?()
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
                peripheral.readRSSI()
                appendLog("N60 GATT ready (1001/1002/0008)")

                if let queued = pendingCommand {
                    pendingCommand = nil
                    setMode(queued)
                }
                resolveReadyWaiters(true)
                onStateChanged?()
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        Task { @MainActor in
            if let error = error {
                appendLog("ERR write \(characteristic.uuid.uuidString.prefix(8)): \(error.localizedDescription)")
            } else {
                appendLog("ACK write \(characteristic.uuid.uuidString.prefix(8)) OK")
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didReadRSSI RSSI: NSNumber, error: Error?) {
        guard error == nil else { return }
        Task { @MainActor in
            let val = RSSI.intValue
            if val < 0 && val > -120 {
                currentRSSI = val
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
                    onBatteryUpdated?(parsed)
                    onStateChanged?()
                }
            case N60Protocol.notifyCharUUID:
                appendLog("RX 1002: \(hex)")
                let snapshot = N60Protocol.parseTLVResponse(data)
                if let m = snapshot.mode {
                    let previousMain = modeState.mainMode
                    modeState = m
                    N60SharedState.shared.modeState = m
                    // Play custom cue when user switches mode via earbud stem long-press
                    if hasReceivedInitialSnapshot && m.mainMode != previousMain {
                        N60SoundEngine.shared.playModeCue(for: m.mainMode)
                    }
                }
                if let wear = snapshot.wearDetection {
                    wearDetectionEnabled = wear
                    N60SharedState.shared.wearDetection = wear
                }
                if let vol = snapshot.promptVolume {
                    promptVolume = vol
                    N60SharedState.shared.promptVolume = vol
                }
                if let maxVol = snapshot.promptVolumeMax, maxVol > 0 {
                    promptVolumeMax = maxVol
                }
                if let bal = snapshot.channelBalance {
                    channelBalance = bal
                    N60SharedState.shared.channelBalance = bal
                }
                hasReceivedInitialSnapshot = true
                onStateChanged?()
            default:
                break
            }
        }
    }
}
