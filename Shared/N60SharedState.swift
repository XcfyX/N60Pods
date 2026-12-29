import Foundation
import WidgetKit

enum N60SoundPreset: String, CaseIterable, Codable, Identifiable {
    case airpods = "airpods"
    case softChime = "softChime"
    case minimalClick = "minimalClick"
    case customFile = "customFile"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .airpods: return "AirPods 质感双音"
        case .softChime: return "柔和风铃"
        case .minimalClick: return "极简轻点"
        case .customFile: return "自定义音频文件"
        }
    }
}

final class N60SharedState {
    static let shared = N60SharedState()
    static let appGroupID = "group.com.n60pods.shared"

    private enum Keys {
        static let peripheralUUID = "n60.peripheralUUID"
        static let deviceName = "n60.deviceName"
        static let modeState = "n60.modeState"
        static let batteryState = "n60.batteryState"
        static let isConnected = "n60.isConnected"
        static let updatedAt = "n60.updatedAt"

        static let promptVolume = "n60.promptVolume"
        static let wearDetection = "n60.wearDetection"
        static let channelBalance = "n60.channelBalance"

        static let customSoundEnabled = "n60.customSoundEnabled"
        static let customSoundPreset = "n60.customSoundPreset"
        static let customSoundVolume = "n60.customSoundVolume"
        static let customSoundFileName = "n60.customSoundFileName"

        static let isConversationMode = "n60.isConversationMode"
        static let modeBeforeConversation = "n60.modeBeforeConversation"

        static let autoTransparencyOnCall = "n60.autoTransparencyOnCall"
        static let lowBatteryAlertsEnabled = "n60.lowBatteryAlertsEnabled"

        static let lastDisconnectedLat = "n60.lastDisconnectedLat"
        static let lastDisconnectedLon = "n60.lastDisconnectedLon"
        static let lastDisconnectedAt = "n60.lastDisconnectedAt"
    }

    private var defaults: UserDefaults {
        UserDefaults(suiteName: Self.appGroupID) ?? .standard
    }

    var sharedContainerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Self.appGroupID)
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
    }

    var customAudioFileURL: URL? {
        guard let dir = sharedContainerURL,
              let name = customSoundFileName, !name.isEmpty else { return nil }
        return dir.appendingPathComponent(name)
    }

    var savedPeripheralUUID: UUID? {
        get {
            guard let str = defaults.string(forKey: Keys.peripheralUUID) else { return nil }
            return UUID(uuidString: str)
        }
        set { defaults.set(newValue?.uuidString, forKey: Keys.peripheralUUID) }
    }

    var deviceName: String {
        get { defaults.string(forKey: Keys.deviceName) ?? "QCY MeloBuds N60" }
        set { defaults.set(newValue, forKey: Keys.deviceName) }
    }

    var isConnected: Bool {
        get { defaults.bool(forKey: Keys.isConnected) }
        set {
            defaults.set(newValue, forKey: Keys.isConnected)
            defaults.set(Date().timeIntervalSince1970, forKey: Keys.updatedAt)
            reloadWidgets()
        }
    }

    var modeState: N60Protocol.ModeState {
        get {
            guard let data = defaults.data(forKey: Keys.modeState),
                  let decoded = try? JSONDecoder().decode(N60Protocol.ModeState.self, from: data) else {
                return .normal
            }
            return decoded
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: Keys.modeState)
                defaults.set(Date().timeIntervalSince1970, forKey: Keys.updatedAt)
                reloadWidgets()
            }
        }
    }

    var batteryState: N60Protocol.BatteryState {
        get {
            guard let data = defaults.data(forKey: Keys.batteryState),
                  let decoded = try? JSONDecoder().decode(N60Protocol.BatteryState.self, from: data) else {
                return N60Protocol.BatteryState(left: nil, right: nil, caseLevel: nil)
            }
            return decoded
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: Keys.batteryState)
                defaults.set(Date().timeIntervalSince1970, forKey: Keys.updatedAt)
                reloadWidgets()
            }
        }
    }

    var updatedAt: Date? {
        let ts = defaults.double(forKey: Keys.updatedAt)
        return ts > 0 ? Date(timeIntervalSince1970: ts) : nil
    }

    // MARK: - Hardware Settings

    var promptVolume: Int {
        get { defaults.object(forKey: Keys.promptVolume) as? Int ?? 4 }
        set { defaults.set(newValue, forKey: Keys.promptVolume) }
    }

    var wearDetection: Bool {
        get { defaults.object(forKey: Keys.wearDetection) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.wearDetection) }
    }

    var channelBalance: Int {
        get { defaults.object(forKey: Keys.channelBalance) as? Int ?? 50 }
        set { defaults.set(newValue, forKey: Keys.channelBalance) }
    }

    // MARK: - Custom Prompt Sound

    var customSoundEnabled: Bool {
        get { defaults.object(forKey: Keys.customSoundEnabled) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.customSoundEnabled) }
    }

    var customSoundPreset: N60SoundPreset {
        get {
            guard let raw = defaults.string(forKey: Keys.customSoundPreset),
                  let preset = N60SoundPreset(rawValue: raw) else {
                return .airpods
            }
            return preset
        }
        set { defaults.set(newValue.rawValue, forKey: Keys.customSoundPreset) }
    }

    var customSoundVolume: Float {
        get {
            if let v = defaults.object(forKey: Keys.customSoundVolume) as? Float {
                return v
            }
            return 0.72
        }
        set { defaults.set(newValue, forKey: Keys.customSoundVolume) }
    }

    var customSoundFileName: String? {
        get { defaults.string(forKey: Keys.customSoundFileName) }
        set { defaults.set(newValue, forKey: Keys.customSoundFileName) }
    }

    // MARK: - Conversation / Coffee Mode

    var isConversationMode: Bool {
        get { defaults.bool(forKey: Keys.isConversationMode) }
        set {
            defaults.set(newValue, forKey: Keys.isConversationMode)
            reloadWidgets()
        }
    }

    var modeBeforeConversation: N60Protocol.ModeState? {
        get {
            guard let data = defaults.data(forKey: Keys.modeBeforeConversation) else { return nil }
            return try? JSONDecoder().decode(N60Protocol.ModeState.self, from: data)
        }
        set {
            if let val = newValue, let data = try? JSONEncoder().encode(val) {
                defaults.set(data, forKey: Keys.modeBeforeConversation)
            } else {
                defaults.removeObject(forKey: Keys.modeBeforeConversation)
            }
        }
    }

    // MARK: - Smart Automations

    var autoTransparencyOnCall: Bool {
        get { defaults.object(forKey: Keys.autoTransparencyOnCall) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.autoTransparencyOnCall) }
    }

    var lowBatteryAlertsEnabled: Bool {
        get { defaults.object(forKey: Keys.lowBatteryAlertsEnabled) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.lowBatteryAlertsEnabled) }
    }

    // MARK: - Find My Lite (Last Disconnected Location)

    var lastDisconnectedLat: Double? {
        get { defaults.object(forKey: Keys.lastDisconnectedLat) as? Double }
        set { defaults.set(newValue, forKey: Keys.lastDisconnectedLat) }
    }

    var lastDisconnectedLon: Double? {
        get { defaults.object(forKey: Keys.lastDisconnectedLon) as? Double }
        set { defaults.set(newValue, forKey: Keys.lastDisconnectedLon) }
    }

    var lastDisconnectedAt: Date? {
        get {
            let ts = defaults.double(forKey: Keys.lastDisconnectedAt)
            return ts > 0 ? Date(timeIntervalSince1970: ts) : nil
        }
        set {
            if let date = newValue {
                defaults.set(date.timeIntervalSince1970, forKey: Keys.lastDisconnectedAt)
            } else {
                defaults.removeObject(forKey: Keys.lastDisconnectedAt)
            }
        }
    }

    func reloadWidgets() {
        WidgetCenter.shared.reloadAllTimelines()
        if #available(iOS 18.0, *) {
            ControlCenter.shared.reloadAllControls()
        }
    }
}
