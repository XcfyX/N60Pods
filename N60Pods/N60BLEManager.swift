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
            case .scanning: return "正在查找耳机..."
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
    @Published var gameModeEnabled: Bool = false
    @Published var sleepModeEnabled: Bool = false
    @Published var isConversationMode: Bool = N60SharedState.shared.isConversationMode
    @Published var currentRSSI: Int?
    @Published var writeModeDescription: String = "自动"
    @Published var logs: [String] = []

    var onStateChanged: (() -> Void)?
    var onBatteryUpdated: ((N60Protocol.BatteryState) -> Void)?
    var onDisconnected: (() -> Void)?

    private var centralManager: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var writeChar: CBCharacteristic?
    private var notifyChar: CBCharacteristic?
    private var batteryChar: CBCharacteristic?
    private var keyMapChar: CBCharacteristic?

    /// Dynamically chosen based on CBCharacteristicProperties and fallback on writeNotPermitted
    private var preferredWriteType: CBCharacteristicWriteType = .withoutResponse
    private var lastWrittenCommand: Data?
    private var lastModeCommandSentAt: Date = .distantPast
    private var lastModeCommandTarget: N60Protocol.ModeState?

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
        if logs.count > 120 {
            logs.removeLast(logs.count - 120)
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
            appendLog("Found connected A001: \(existing.name ?? existing.identifier.uuidString)")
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
                self.appendLog("Scan timeout. Open case or ensure Bluetooth is connected.")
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
        keyMapChar = nil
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

    // MARK: - Smart Characteristic Write Helper

    private func writePacket(_ data: Data, label: String) {
        guard let p = peripheral, let w = writeChar, p.state == .connected else {
            appendLog("Skip TX (\(label)): not connected")
            return
        }
        lastWrittenCommand = data
        let typeLabel = (preferredWriteType == .withoutResponse) ? "WNR" : "WR"
        appendLog("TX 1001 [\(typeLabel)]: \(N60Protocol.hexString(data)) (\(label))")
        p.writeValue(data, for: w, type: preferredWriteType)
    }

    // MARK: - Mode Control

    func setMode(_ mode: N60Protocol.ModeState, playSound: Bool = true) {
        let modeChanged = (mode.mainMode != modeState.mainMode)
        modeState = mode
        N60SharedState.shared.modeState = mode
        lastModeCommandSentAt = Date()
        lastModeCommandTarget = mode

        if mode != .transparencyVocal && isConversationMode {
            isConversationMode = false
            N60SharedState.shared.isConversationMode = false
        }

        if playSound && modeChanged {
            N60SoundEngine.shared.playModeCue(for: mode.mainMode)
        }

        onStateChanged?()

        guard let p = peripheral, writeChar != nil, p.state == .connected else {
            pendingCommand = mode
            appendLog("Queuing mode \(mode.displayTitle) until connected...")
            startAutoConnect()
            return
        }

        writePacket(mode.commandData, label: mode.displayTitle)

        // Read back 0x17 after 350ms to confirm hardware state
        Task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            self.writePacket(N60Protocol.queryANCCommand(), label: "query 0x17")
        }
    }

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

    // MARK: - Hardware Settings Commands

    func setPromptVolume(_ level: Int) {
        let clamped = max(0, min(promptVolumeMax, level))
        promptVolume = clamped
        N60SharedState.shared.promptVolume = clamped
        writePacket(N60Protocol.setPromptVolumeCommand(clamped), label: "0x1D vol=\(clamped)")

        Task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            self.writePacket(N60Protocol.queryPromptVolumeCommand(), label: "query 0x1D")
        }
    }

    func setWearDetection(_ enabled: Bool) {
        wearDetectionEnabled = enabled
        N60SharedState.shared.wearDetection = enabled
        writePacket(N60Protocol.setWearDetectionCommand(enabled: enabled), label: "0x2C wear=\(enabled)")

        Task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            self.writePacket(N60Protocol.queryWearDetectionCommand(), label: "query 0x2C")
        }
    }

    func setChannelBalance(_ balance: Int) {
        let clamped = max(0, min(100, balance))
        channelBalance = clamped
        N60SharedState.shared.channelBalance = clamped
        writePacket(N60Protocol.setChannelBalanceCommand(clamped), label: "0x16 bal=\(clamped)")
    }

    func setGameMode(_ enabled: Bool) {
        gameModeEnabled = enabled
        writePacket(N60Protocol.setGameModeCommand(enabled: enabled), label: "0x09 game=\(enabled)")
    }

    func setSleepMode(_ enabled: Bool) {
        sleepModeEnabled = enabled
        writePacket(N60Protocol.setSleepModeCommand(enabled: enabled), label: "0x10 sleep=\(enabled)")
    }

    func refreshStatus() {
        guard let p = peripheral, p.state == .connected else {
            startAutoConnect()
            return
        }
        if let b = batteryChar { p.readValue(for: b) }
        if let n = notifyChar { p.readValue(for: n) }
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

    private func describeProperties(_ props: CBCharacteristicProperties) -> String {
        var list: [String] = []
        if props.contains(.read) { list.append("R") }
        if props.contains(.write) { list.append("W") }
        if props.contains(.writeWithoutResponse) { list.append("WNR") }
        if props.contains(.notify) { list.append("N") }
        if props.contains(.indicate) { list.append("I") }
        return list.joined(separator: ",")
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
                deviceName = name.replacingOccurrences(of: "-APP", with: "")
                N60SharedState.shared.deviceName = deviceName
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
                deviceName = name.replacingOccurrences(of: "-APP", with: "")
                N60SharedState.shared.deviceName = deviceName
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
            keyMapChar = nil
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
                appendLog("Found service A001, discovering all characteristics...")
                peripheral.discoverCharacteristics(nil, for: service)
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        Task { @MainActor in
            if let error = error {
                appendLog("Char discovery error: \(error.localizedDescription)")
                return
            }
            guard let chars = service.characteristics else { return }
            for c in chars {
                let shortUUID = c.uuid.uuidString
                appendLog("Char \(shortUUID) props=[\(describeProperties(c.properties))]")

                switch c.uuid {
                case N60Protocol.writeCharUUID:
                    writeChar = c
                    if c.properties.contains(.writeWithoutResponse) {
                        preferredWriteType = .withoutResponse
                        writeModeDescription = "无应答直写 (WNR)"
                    } else if c.properties.contains(.write) {
                        preferredWriteType = .withResponse
                        writeModeDescription = "带应答写入 (WR)"
                    }
                case N60Protocol.notifyCharUUID:
                    notifyChar = c
                    peripheral.setNotifyValue(true, for: c)
                    peripheral.readValue(for: c)
                case N60Protocol.batteryCharUUID:
                    batteryChar = c
                    peripheral.setNotifyValue(true, for: c)
                    peripheral.readValue(for: c)
                case N60Protocol.keyMapCharUUID:
                    keyMapChar = c
                    if c.properties.contains(.read) {
                        peripheral.readValue(for: c)
                    }
                default:
                    break
                }
            }

            if writeChar != nil {
                connectionState = .connected
                N60SharedState.shared.isConnected = true
                peripheral.readRSSI()
                appendLog("N60 GATT ready (\(writeModeDescription))")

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
                // Automatic fallback to writeWithoutResponse if .withResponse was rejected
                if preferredWriteType == .withResponse,
                   characteristic.properties.contains(.writeWithoutResponse),
                   let retryData = lastWrittenCommand {
                    preferredWriteType = .withoutResponse
                    writeModeDescription = "无应答直写 (WNR 自动回退)"
                    appendLog("Fallback -> WNR resending \(N60Protocol.hexString(retryData))")
                    peripheral.writeValue(retryData, for: characteristic, type: .withoutResponse)
                }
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
                    // AncEchoGuard: ignore stale echo within 2.5s of our own command
                    let withinGuard = Date().timeIntervalSince(lastModeCommandSentAt) < 2.5
                    if withinGuard, let target = lastModeCommandTarget, m.mainMode != target.mainMode {
                        appendLog("AncEchoGuard dropped stale echo: \(m.displayTitle)")
                    } else {
                        let previousMain = modeState.mainMode
                        modeState = m
                        N60SharedState.shared.modeState = m
                        if hasReceivedInitialSnapshot && m.mainMode != previousMain {
                            N60SoundEngine.shared.playModeCue(for: m.mainMode)
                        }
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
                if let game = snapshot.gameMode {
                    gameModeEnabled = game
                }
                if let sleep = snapshot.sleepMode {
                    sleepModeEnabled = sleep
                }
                hasReceivedInitialSnapshot = true
                onStateChanged?()
            default:
                break
            }
        }
    }
}
