import SwiftUI
import AppIntents

@main
struct N60PodsApp: App {
    @StateObject private var ble = N60BLEManager.shared
    @StateObject private var smart = N60SmartFeatures.shared

    init() {
        _ = N60SmartFeatures.shared
        N60AppShortcuts.updateAppShortcutParameters()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(ble)
                .environmentObject(smart)
                .onAppear {
                    ble.startAutoConnect()
                    smart.syncLiveActivityStatus()
                }
                .onOpenURL { url in
                    handleDeepLink(url)
                }
        }
    }

    private func handleDeepLink(_ url: URL) {
        guard url.scheme == "n60pods", url.host == "mode" else { return }
        switch url.lastPathComponent {
        case "anc":
            ble.setMode(.ancAdaptive)
        case "transparency":
            ble.setMode(.transparencyDefault)
        case "normal":
            ble.setMode(.normal)
        case "conversation":
            Task { _ = await ble.toggleConversationMode() }
        default:
            break
        }
    }
}

struct N60AppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: CycleN60ModeIntent(),
            phrases: [
                "用 \(.applicationName) 切换降噪模式",
                "切换 \(.applicationName) 模式"
            ],
            shortTitle: "切换降噪模式",
            systemImageName: "ear.badge.waveform"
        )
        AppShortcut(
            intent: ToggleConversationModeIntent(),
            phrases: [
                "打开 \(.applicationName) 对话模式",
                "\(.applicationName) 咖啡模式"
            ],
            shortTitle: "对话模式",
            systemImageName: "cup.and.saucer.fill"
        )
        AppShortcut(
            intent: SetN60ModeIntent(preset: .ancAdaptive),
            phrases: [
                "打开 \(.applicationName) 降噪",
                "\(.applicationName) 自适应降噪"
            ],
            shortTitle: "开启自适应降噪",
            systemImageName: "ear.badge.waveform"
        )
        AppShortcut(
            intent: SetN60ModeIntent(preset: .transparency),
            phrases: [
                "打开 \(.applicationName) 通透",
                "\(.applicationName) 通透模式"
            ],
            shortTitle: "开启通透模式",
            systemImageName: "waveform.and.person.filled"
        )
        AppShortcut(
            intent: GetN60BatteryIntent(),
            phrases: [
                "查询 \(.applicationName) 电量",
                "\(.applicationName) 还有多少电"
            ],
            shortTitle: "查询耳机电量",
            systemImageName: "battery.100"
        )
    }
}
