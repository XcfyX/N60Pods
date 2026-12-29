import Foundation
import AppIntents

enum N60QuickPreset: String, AppEnum {
    case ancAdaptive
    case ancAntiWind
    case ancCommute
    case ancIndoor
    case transparency
    case transparencyVocal
    case normal

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "降噪模式"

    static var caseDisplayRepresentations: [N60QuickPreset: DisplayRepresentation] = [
        .ancAdaptive: "自适应降噪",
        .ancAntiWind: "抗风噪",
        .ancCommute: "通勤降噪",
        .ancIndoor: "室内降噪",
        .transparency: "通透模式",
        .transparencyVocal: "人声增强通透",
        .normal: "关闭"
    ]

    var modeState: N60Protocol.ModeState {
        switch self {
        case .ancAdaptive:
            return .ancAdaptive
        case .ancAntiWind:
            return .ancAntiWind
        case .ancCommute:
            return N60Protocol.ModeState(mainMode: .anc, scene: N60Protocol.ANCScene.commute.rawValue, level: 0x02)
        case .ancIndoor:
            return N60Protocol.ModeState(mainMode: .anc, scene: N60Protocol.ANCScene.indoor.rawValue, level: 0x01)
        case .transparency:
            return .transparencyDefault
        case .transparencyVocal:
            return .transparencyVocal
        case .normal:
            return .normal
        }
    }
}

/// Conforms to `LiveActivityIntent` so tapping buttons in Dynamic Island / Lock Screen
/// runs silently in the background without launching or jumping into the app!
struct CycleN60ModeIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "循环切换 N60 降噪模式"
    static var description = IntentDescription("在自适应降噪、通透、关闭模式之间一键循环切换。")
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let next = N60SharedState.shared.modeState.nextQuickMode()
        let ok = await N60BLEManager.shared.sendModeAsync(next)
        if ok {
            return .result(dialog: "已切换为\(next.displayTitle)")
        } else {
            return .result(dialog: "未连接到 QCY N60，请确认耳机已佩戴并连接蓝牙")
        }
    }
}

struct SetN60ModeIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "设置 N60 降噪模式"
    static var description = IntentDescription("将 QCY MeloBuds N60 切换到指定的降噪、通透或关闭模式。")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "模式", default: .ancAdaptive)
    var preset: N60QuickPreset

    init() {}

    init(preset: N60QuickPreset) {
        self.preset = preset
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let target = preset.modeState
        let ok = await N60BLEManager.shared.sendModeAsync(target)
        if ok {
            return .result(dialog: "已将 N60 切换为\(target.displayTitle)")
        } else {
            return .result(dialog: "未连接到 QCY N60，请先佩戴耳机或打开 N60Pods")
        }
    }
}

struct ToggleConversationModeIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "开关 N60 对话模式"
    static var description = IntentDescription("一键暂停媒体并切换人声增强通透；再次点击自动恢复原降噪模式与播放。")
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let ok = await N60BLEManager.shared.toggleConversationMode()
        let active = N60BLEManager.shared.isConversationMode
        if ok {
            return .result(dialog: active ? "已开启对话模式（人声增强通透）" : "已退出对话模式并恢复降噪")
        } else {
            return .result(dialog: "未连接到 QCY N60，请确认耳机已连接")
        }
    }
}

struct GetN60BatteryIntent: AppIntent {
    static var title: LocalizedStringResource = "查询 N60 电量"
    static var description = IntentDescription("读取 QCY N60 左耳、右耳与充电仓电量。")
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let b = N60SharedState.shared.batteryState
        let l = b.left.map { "\($0)%" } ?? "未知"
        let r = b.right.map { "\($0)%" } ?? "未知"
        let c = b.caseLevel.map { "\($0)%" } ?? "未知"
        return .result(dialog: "左耳 \(l)，右耳 \(r)，充电仓 \(c)")
    }
}
