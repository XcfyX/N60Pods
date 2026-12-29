import Foundation
import Combine
import CallKit
import CoreLocation
import UserNotifications
import ActivityKit

/// Coordinates main-app smart AirPods-like features:
/// 1. Interactive Live Activity (Dynamic Island & Lock Screen)
/// 2. CallKit Auto-Transparency during voice/phone calls
/// 3. Find My Lite (last-disconnected GPS coordinates)
/// 4. Low-Battery Local Notifications (<15% buds / <20% case)
@MainActor
final class N60SmartFeatures: NSObject, ObservableObject {
    static let shared = N60SmartFeatures()

    @Published var isLiveActivityRunning: Bool = false
    @Published var locationAuthStatus: CLAuthorizationStatus = .notDetermined
    @Published var lastDisconnectedCoordinate: CLLocationCoordinate2D?
    @Published var lastDisconnectedAt: Date?

    private let callObserver = CXCallObserver()
    private let locationManager = CLLocationManager()
    private var modeBeforeCall: N60Protocol.ModeState?
    private var isInCallAutoTransparency = false

    private var lastBudAlertTime: Date = .distantPast
    private var lastCaseAlertTime: Date = .distantPast

    private override init() {
        super.init()
        loadSavedLocation()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        locationAuthStatus = locationManager.authorizationStatus

        callObserver.setDelegate(self, queue: .main)
        syncLiveActivityStatus()
        bindBLEHooks()
    }

    private func bindBLEHooks() {
        let ble = N60BLEManager.shared
        ble.onStateChanged = { [weak self] in
            Task { @MainActor in
                self?.updateLiveActivityIfRunning()
            }
        }
        ble.onBatteryUpdated = { [weak self] battery in
            Task { @MainActor in
                self?.checkLowBattery(battery)
            }
        }
        ble.onDisconnected = { [weak self] in
            Task { @MainActor in
                self?.recordDisconnectLocation()
            }
        }
    }

    // MARK: - Live Activity (Dynamic Island & Lock Screen)

    func syncLiveActivityStatus() {
        isLiveActivityRunning = !Activity<N60LiveActivityAttributes>.activities.isEmpty
    }

    func toggleLiveActivity() {
        if isLiveActivityRunning {
            endLiveActivity()
        } else {
            startLiveActivity()
        }
    }

    func startLiveActivity() {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            N60BLEManager.shared.appendLog("Live Activities are disabled in iOS Settings")
            return
        }
        if !Activity<N60LiveActivityAttributes>.activities.isEmpty {
            isLiveActivityRunning = true
            updateLiveActivityIfRunning()
            return
        }

        let ble = N60BLEManager.shared
        let attributes = N60LiveActivityAttributes(deviceName: ble.deviceName)
        let state = makeCurrentLiveState()
        do {
            _ = try Activity<N60LiveActivityAttributes>.request(
                attributes: attributes,
                content: ActivityContent(state: state, staleDate: nil),
                pushType: nil
            )
            isLiveActivityRunning = true
            ble.appendLog("Started Live Activity (Dynamic Island)")
        } catch {
            ble.appendLog("Failed to start Live Activity: \(error.localizedDescription)")
        }
    }

    func updateLiveActivityIfRunning() {
        let activities = Activity<N60LiveActivityAttributes>.activities
        isLiveActivityRunning = !activities.isEmpty
        guard !activities.isEmpty else { return }
        let state = makeCurrentLiveState()
        Task {
            for activity in activities {
                await activity.update(ActivityContent(state: state, staleDate: nil))
            }
        }
    }

    func endLiveActivity() {
        let activities = Activity<N60LiveActivityAttributes>.activities
        let state = makeCurrentLiveState()
        Task {
            for activity in activities {
                await activity.end(ActivityContent(state: state, staleDate: nil), dismissalPolicy: .immediate)
            }
            isLiveActivityRunning = false
        }
    }

    private func makeCurrentLiveState() -> N60LiveActivityAttributes.ContentState {
        let ble = N60BLEManager.shared
        return N60LiveActivityAttributes.ContentState(
            leftBattery: ble.batteryState.left,
            rightBattery: ble.batteryState.right,
            caseBattery: ble.batteryState.caseLevel,
            mode: ble.modeState,
            isConnected: ble.connectionState == .connected,
            isConversationMode: ble.isConversationMode
        )
    }

    // MARK: - Find My Lite (Location on Disconnect)

    func requestLocationPermission() {
        locationManager.requestWhenInUseAuthorization()
    }

    func saveCurrentLocationNow() {
        let status = locationManager.authorizationStatus
        if status == .notDetermined {
            locationManager.requestWhenInUseAuthorization()
            return
        }
        guard status == .authorizedWhenInUse || status == .authorizedAlways else { return }
        locationManager.requestLocation()
    }

    private func recordDisconnectLocation() {
        let now = Date()
        N60SharedState.shared.lastDisconnectedAt = now
        lastDisconnectedAt = now

        let status = locationManager.authorizationStatus
        if status == .authorizedWhenInUse || status == .authorizedAlways {
            locationManager.requestLocation()
        }
    }

    private func loadSavedLocation() {
        if let lat = N60SharedState.shared.lastDisconnectedLat,
           let lon = N60SharedState.shared.lastDisconnectedLon {
            lastDisconnectedCoordinate = CLLocationCoordinate2D(latitude: lat, longitude: lon)
        }
        lastDisconnectedAt = N60SharedState.shared.lastDisconnectedAt
    }

    // MARK: - Low-Battery Local Notifications

    func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func checkLowBattery(_ battery: N60Protocol.BatteryState) {
        guard N60SharedState.shared.lowBatteryAlertsEnabled else { return }
        let now = Date()

        // Earbuds < 15% (45 min cooldown)
        if let lowest = battery.lowestBud, lowest > 0, lowest < 15,
           now.timeIntervalSince(lastBudAlertTime) > 2700 {
            lastBudAlertTime = now
            var detail: [String] = []
            if let l = battery.left { detail.append("左耳 \(l)%") }
            if let r = battery.right { detail.append("右耳 \(r)%") }
            sendLocalNotification(
                id: "n60.low.buds",
                title: "QCY N60 耳机电量偏低",
                body: "\(detail.joined(separator: " / "))，请及时放回充电仓。"
            )
        }

        // Case < 20% (2 hour cooldown)
        if let c = battery.caseLevel, c > 0, c < 20,
           now.timeIntervalSince(lastCaseAlertTime) > 7200 {
            lastCaseAlertTime = now
            sendLocalNotification(
                id: "n60.low.case",
                title: "QCY N60 充电仓电量不足",
                body: "充电仓仅剩 \(c)%，建议尽快充电。"
            )
        }
    }

    private func sendLocalNotification(id: String, title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}

// MARK: - CallKit Auto-Transparency

extension N60SmartFeatures: CXCallObserverDelegate {
    nonisolated func callObserver(_ callObserver: CXCallObserver, callChanged call: CXCall) {
        Task { @MainActor in
            guard N60SharedState.shared.autoTransparencyOnCall else { return }
            let ble = N60BLEManager.shared
            guard ble.connectionState == .connected else { return }

            if call.hasConnected && !call.hasEnded {
                if !isInCallAutoTransparency && ble.modeState.mainMode != .transparency {
                    modeBeforeCall = ble.modeState
                    isInCallAutoTransparency = true
                    ble.appendLog("CallKit active call -> auto Transparency")
                    ble.setMode(.transparencyDefault, playSound: false)
                }
            } else if call.hasEnded {
                let anyActive = callObserver.calls.contains { !$0.hasEnded }
                if !anyActive && isInCallAutoTransparency {
                    isInCallAutoTransparency = false
                    let restore = modeBeforeCall ?? .ancAdaptive
                    modeBeforeCall = nil
                    ble.appendLog("CallKit call ended -> restore \(restore.displayTitle)")
                    ble.setMode(restore, playSound: false)
                }
            }
        }
    }
}

// MARK: - CoreLocation Delegate

extension N60SmartFeatures: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            locationAuthStatus = manager.authorizationStatus
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        Task { @MainActor in
            let coord = loc.coordinate
            N60SharedState.shared.lastDisconnectedLat = coord.latitude
            N60SharedState.shared.lastDisconnectedLon = coord.longitude
            let now = Date()
            N60SharedState.shared.lastDisconnectedAt = now
            lastDisconnectedCoordinate = coord
            lastDisconnectedAt = now
            N60BLEManager.shared.appendLog(String(format: "Saved location: %.4f, %.4f", coord.latitude, coord.longitude))
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            N60BLEManager.shared.appendLog("Location update skipped: \(error.localizedDescription)")
        }
    }
}
