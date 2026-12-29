import Foundation
import CoreBluetooth

/// Hardware-verified BLE GATT protocol for QCY MeloBuds N60 (ht19 / modelId 23874 / Wuqi WQ7035AX-B)
enum N60Protocol {
    static let serviceUUID = CBUUID(string: "0000A001-0000-1000-8000-00805F9B34FB")
    static let writeCharUUID = CBUUID(string: "00001001-0000-1000-8000-00805F9B34FB")
    static let notifyCharUUID = CBUUID(string: "00001002-0000-1000-8000-00805F9B34FB")
    static let batteryCharUUID = CBUUID(string: "00000008-0000-1000-8000-00805F9B34FB")
    static let keyMapCharUUID = CBUUID(string: "0000000D-0000-1000-8000-00805F9B34FB")

    /// QCY BLE Manufacturer Company IDs (0x521C = 21020, 0x522C = 21036, 0x05D6 = 1494)
    static let qcyCompanyIDs: Set<UInt16> = [0x521C, 0x522C, 0x05D6]

    enum MainMode: UInt8, CaseIterable, Codable, Identifiable, Hashable {
        case anc = 0x01
        case normal = 0x02
        case transparency = 0x03

        var id: UInt8 { rawValue }

        var title: String {
            switch self {
            case .anc: return "降噪"
            case .normal: return "关闭"
            case .transparency: return "通透"
            }
        }

        var symbolName: String {
            switch self {
            case .anc: return "ear.badge.waveform"
            case .normal: return "airpodspro"
            case .transparency: return "waveform.and.person.filled"
            }
        }
    }

    enum ANCScene: UInt8, CaseIterable, Codable, Identifiable {
        case adaptive = 0x05
        case indoor = 0x01
        case commute = 0x02
        case noisy = 0x03
        case antiWind = 0x04

        var id: UInt8 { rawValue }

        var title: String {
            switch self {
            case .adaptive: return "自适应"
            case .indoor: return "室内"
            case .commute: return "通勤"
            case .noisy: return "嘈杂"
            case .antiWind: return "抗风噪"
            }
        }

        var supportsStrength: Bool {
            switch self {
            case .indoor, .commute, .noisy: return true
            case .adaptive, .antiWind: return false
            }
        }
    }

    enum TransparencySubMode: UInt8, CaseIterable, Codable, Identifiable {
        case standard = 0x01
        case vocalBoost = 0x02

        var id: UInt8 { rawValue }

        var title: String {
            switch self {
            case .standard: return "普通通透"
            case .vocalBoost: return "人声增强"
            }
        }
    }

    struct ModeState: Equatable, Codable, Hashable {
        var mainMode: MainMode
        var scene: UInt8
        var level: UInt8

        static let ancAdaptive = ModeState(mainMode: .anc, scene: ANCScene.adaptive.rawValue, level: 0x00)
        static let ancAntiWind = ModeState(mainMode: .anc, scene: ANCScene.antiWind.rawValue, level: 0x00)
        static let normal = ModeState(mainMode: .normal, scene: 0x00, level: 0x00)
        static let transparencyDefault = ModeState(mainMode: .transparency, scene: TransparencySubMode.standard.rawValue, level: 0x06)
        static let transparencyVocal = ModeState(mainMode: .transparency, scene: TransparencySubMode.vocalBoost.rawValue, level: 0x00)

        var commandData: Data {
            Data([0xFF, 0x05, 0x17, 0x03, mainMode.rawValue, scene, level])
        }

        var displayTitle: String {
            switch mainMode {
            case .normal:
                return "关闭"
            case .anc:
                let sceneName = ANCScene(rawValue: scene)?.title ?? "降噪"
                if let s = ANCScene(rawValue: scene), s.supportsStrength {
                    return "\(sceneName) · \(Int(level) + 1)档"
                }
                return sceneName
            case .transparency:
                if scene == TransparencySubMode.vocalBoost.rawValue {
                    return "人声增强"
                }
                return "通透 · \(max(1, min(6, Int(level))))档"
            }
        }

        func nextQuickMode() -> ModeState {
            switch mainMode {
            case .anc:
                return .transparencyDefault
            case .transparency:
                return .normal
            case .normal:
                return .ancAdaptive
            }
        }
    }

    struct BatteryState: Equatable, Codable, Hashable {
        var left: Int?
        var right: Int?
        var caseLevel: Int?

        static func parse(from data: Data) -> BatteryState? {
            guard data.count >= 3 else { return nil }
            let l = Int(data[0])
            let r = Int(data[1])
            let c = Int(data[2])
            return BatteryState(
                left: (0...100).contains(l) ? l : nil,
                right: (0...100).contains(r) ? r : nil,
                caseLevel: (0...100).contains(c) ? c : nil
            )
        }

        var lowestBud: Int? {
            switch (left, right) {
            case let (l?, r?): return min(l, r)
            case let (l?, nil): return l
            case let (nil, r?): return r
            case (nil, nil): return nil
            }
        }
    }

    struct ParsedSnapshot {
        var mode: ModeState?
        var wearDetection: Bool?
        var promptVolume: Int?
        var promptVolumeMax: Int?
        var channelBalance: Int?
        var gameMode: Bool?
        var sleepMode: Bool?
    }

    // MARK: - Verified Query Commands (Opcode 0xFE)

    static func queryANCCommand() -> Data {
        Data([0xFF, 0x03, 0xFE, 0x01, 0x17])
    }

    static func queryWearDetectionCommand() -> Data {
        Data([0xFF, 0x03, 0xFE, 0x01, 0x2C])
    }

    static func queryPromptVolumeCommand() -> Data {
        Data([0xFF, 0x03, 0xFE, 0x01, 0x1D])
    }

    static func queryChannelBalanceCommand() -> Data {
        Data([0xFF, 0x03, 0xFE, 0x01, 0x16])
    }

    // MARK: - Verified Write Commands

    /// Live-verified on N60 & Wuqi: FF 04 1D 02 <vol> 00 (0 = DSP mute, 1..15 volume)
    static func setPromptVolumeCommand(_ level: Int) -> Data {
        let clamped = UInt8(max(0, min(15, level)))
        return Data([0xFF, 0x04, 0x1D, 0x02, clamped, 0x00])
    }

    /// Wuqi 0x2C wear detection: On = 01 01 01, Disable = 02 01 01
    static func setWearDetectionCommand(enabled: Bool) -> Data {
        let first: UInt8 = enabled ? 0x01 : 0x02
        return Data([0xFF, 0x05, 0x2C, 0x03, first, 0x01, 0x01])
    }

    /// Channel balance: 0x32 = 50 center (0 full left, 100 full right)
    static func setChannelBalanceCommand(_ balance: Int) -> Data {
        let clamped = UInt8(max(0, min(100, balance)))
        return Data([0xFF, 0x03, 0x16, 0x01, clamped])
    }

    /// Game mode (0x09): 01 = ON, 02 = OFF
    static func setGameModeCommand(enabled: Bool) -> Data {
        Data([0xFF, 0x03, 0x09, 0x01, enabled ? 0x01 : 0x02])
    }

    /// Sleep mode (0x10): 01 = ON, 00 = OFF
    static func setSleepModeCommand(enabled: Bool) -> Data {
        Data([0xFF, 0x03, 0x10, 0x01, enabled ? 0x01 : 0x00])
    }

    static func parseTLVResponse(_ data: Data) -> ParsedSnapshot {
        var result = ParsedSnapshot()
        let bytes = [UInt8](data)
        guard bytes.count >= 4, bytes[0] == 0xFF else { return result }

        let totalBodyLen = Int(bytes[1])
        let end = min(bytes.count, 2 + totalBodyLen)
        var i = 2
        while i + 1 < end {
            let opcode = bytes[i]
            let paramLen = Int(bytes[i + 1])
            let valueStart = i + 2
            let valueEnd = valueStart + paramLen
            guard valueEnd <= end else { break }

            let payload = Array(bytes[valueStart..<valueEnd])
            switch opcode {
            case 0x17 where payload.count >= 3:
                if let m = MainMode(rawValue: payload[0]) {
                    result.mode = ModeState(mainMode: m, scene: payload[1], level: payload[2])
                }
            case 0x2C where payload.count >= 1:
                result.wearDetection = (payload[0] == 0x01)
            case 0x1D where payload.count >= 1:
                result.promptVolume = Int(payload[0])
                if payload.count >= 2 {
                    result.promptVolumeMax = Int(payload[1])
                }
            case 0x16 where payload.count >= 1:
                result.channelBalance = Int(payload[0])
            case 0x09 where payload.count >= 1:
                result.gameMode = (payload[0] == 0x01)
            case 0x10 where payload.count >= 1:
                result.sleepMode = (payload[0] == 0x01)
            default:
                break
            }
            i = valueEnd
        }
        return result
    }

    static func hexString(_ data: Data) -> String {
        data.map { String(format: "%02X", $0) }.joined(separator: " ")
    }
}
