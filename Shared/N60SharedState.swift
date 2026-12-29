import Foundation
import WidgetKit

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
        static let lastANCScene = "n60.lastANCScene"
        static let lastANCLevel = "n60.lastANCLevel"
        static let lastTransLevel = "n60.lastTransLevel"
    }

    private var defaults: UserDefaults {
        UserDefaults(suiteName: Self.appGroupID) ?? .standard
    }

    var savedPeripheralUUID: UUID? {
        get {
            guard let str = defaults.string(forKey: Keys.peripheralUUID) else { return nil }
            return UUID(uuidString: str)
        }
        set {
            defaults.set(newValue?.uuidString, forKey: Keys.peripheralUUID)
        }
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

    func reloadWidgets() {
        WidgetCenter.shared.reloadAllTimelines()
        if #available(iOS 18.0, *) {
            ControlCenter.shared.reloadAllControls()
        }
    }
}
