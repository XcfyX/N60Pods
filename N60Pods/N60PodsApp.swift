import SwiftUI
import AppIntents

@main
struct N60PodsApp: App {
    @StateObject private var ble = N60BLEManager.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(ble)
                .onAppear {
                    ble.startAutoConnect()
                }
        }
    }
}

struct N60AppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: CycleN60ModeIntent(),
            phrases: [
                "用 \(.applicationName) 切换降噪",
                "用 \(.applicationName) 切换耳机模式"
            ],
            shortTitle: "切换降噪模式",
            systemImageName: "ear.badge.waveform"
        )
        AppShortcut(
            intent: SetN60ModeIntent(preset: .ancAdaptive),
            phrases: [
                "用 \(.applicationName) 开启降噪"
            ],
            shortTitle: "开启自适应降噪",
            systemImageName: "ear.badge.waveform"
        )
        AppShortcut(
            intent: SetN60ModeIntent(preset: .transparency),
            phrases: [
                "用 \(.applicationName) 开启通透"
            ],
            shortTitle: "开启通透模式",
            systemImageName: "waveform.and.person.filled"
        )
        AppShortcut(
            intent: SetN60ModeIntent(preset: .normal),
            phrases: [
                "用 \(.applicationName) 关闭降噪"
            ],
            shortTitle: "关闭降噪",
            systemImageName: "airpodspro"
        )
        AppShortcut(
            intent: GetN60BatteryIntent(),
            phrases: [
                "用 \(.applicationName) 查耳机电量"
            ],
            shortTitle: "查询耳机电量",
            systemImageName: "battery.100"
        )
    }
}
