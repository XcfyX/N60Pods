import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct SettingsView: View {
    @EnvironmentObject var ble: N60BLEManager
    @EnvironmentObject var smart: N60SmartFeatures

    @State private var customSoundEnabled: Bool = N60SharedState.shared.customSoundEnabled
    @State private var customSoundPreset: N60SoundPreset = N60SharedState.shared.customSoundPreset
    @State private var customSoundVolume: Double = Double(N60SharedState.shared.customSoundVolume)
    @State private var customFileName: String? = N60SharedState.shared.customSoundFileName
    @State private var showAudioImporter: Bool = false
    @State private var importMessage: String?

    @State private var autoTransparencyOnCall: Bool = N60SharedState.shared.autoTransparencyOnCall
    @State private var lowBatteryAlertsEnabled: Bool = N60SharedState.shared.lowBatteryAlertsEnabled

    var body: some View {
        NavigationStack {
            Form {
                nativePromptVolumeSection
                customSoundSection
                hardwareSettingsSection
                smartAutomationsSection
                diagnosticsLinkSection
            }
            .navigationTitle("设置")
            .fileImporter(
                isPresented: $showAudioImporter,
                allowedContentTypes: [.audio],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    if let url = urls.first {
                        do {
                            let imported = try N60SoundEngine.shared.importCustomAudio(from: url)
                            customFileName = imported
                            customSoundPreset = .customFile
                            importMessage = "已导入：\(imported)"
                            N60SoundEngine.shared.playModeCue(for: .anc, force: true)
                        } catch {
                            importMessage = "导入失败：\(error.localizedDescription)"
                        }
                    }
                case .failure(let error):
                    importMessage = "选择取消：\(error.localizedDescription)"
                }
            }
        }
    }

    // MARK: - 1. Native Firmware Prompt Volume (0x1D)

    private var nativePromptVolumeSection: some View {
        Section {
            HStack {
                AppleIconBadge(symbol: "speaker.wave.2.fill", color: .indigo)
                Text("耳机原生提示音")
                Spacer()
                Text(ble.promptVolume == 0 ? "已静音 (0)" : "\(ble.promptVolume) / \(ble.promptVolumeMax)")
                    .font(.subheadline.monospacedDigit().weight(.medium))
                    .foregroundStyle(ble.promptVolume == 0 ? .green : .secondary)
            }

            HStack(spacing: 8) {
                promptQuickButton("0 静音", level: 0)
                promptQuickButton("1 极小", level: 1)
                promptQuickButton("4 较小", level: 4)
                promptQuickButton("6 中等", level: 6)
                promptQuickButton("8 较大", level: 8)
            }

            Slider(
                value: Binding(
                    get: { Double(ble.promptVolume) },
                    set: { ble.promptVolume = Int($0.rounded()) }
                ),
                in: 0...Double(max(15, ble.promptVolumeMax)),
                step: 1
            ) { editing in
                if !editing {
                    ble.setPromptVolume(ble.promptVolume)
                }
            }
        } header: {
            Text("耳机提示音音量")
        } footer: {
            Text("写入 0 可在耳机 DSP 层直接静音原生英文人声提示，再配合下方自定义提示音可还原 AirPods 质感。")
        }
    }

    private func promptQuickButton(_ title: String, level: Int) -> some View {
        let active = (ble.promptVolume == level)
        return Button {
            ble.setPromptVolume(level)
        } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(active ? Color.accentColor : Color(.tertiarySystemFill))
                .foregroundStyle(active ? .white : .primary)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 2. Custom Mode-Switch Prompt Sound Engine

    private var customSoundSection: some View {
        Section {
            Toggle(isOn: $customSoundEnabled) {
                HStack(spacing: 12) {
                    AppleIconBadge(symbol: "waveform", color: .cyan)
                    Text("自定义切换提示音")
                }
            }
            .onChange(of: customSoundEnabled) { _, val in
                N60SharedState.shared.customSoundEnabled = val
            }

            if customSoundEnabled {
                Picker("提示音风格", selection: $customSoundPreset) {
                    ForEach(N60SoundPreset.allCases) { preset in
                        Text(preset.title).tag(preset)
                    }
                }
                .onChange(of: customSoundPreset) { _, val in
                    N60SharedState.shared.customSoundPreset = val
                    N60SoundEngine.shared.playModeCue(for: .anc, force: true)
                }

                HStack(spacing: 12) {
                    Text("提示音量")
                    Slider(value: $customSoundVolume, in: 0.1...1.0, step: 0.05) { editing in
                        if !editing {
                            N60SharedState.shared.customSoundVolume = Float(customSoundVolume)
                            N60SoundEngine.shared.playModeCue(for: .anc, force: true)
                        }
                    }
                    Text("\(Int(customSoundVolume * 100))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 36, alignment: .trailing)
                }

                HStack(spacing: 8) {
                    Button("试听降噪") { N60SoundEngine.shared.playModeCue(for: .anc, force: true) }
                        .buttonStyle(.bordered).controlSize(.small)
                    Button("试听通透") { N60SoundEngine.shared.playModeCue(for: .transparency, force: true) }
                        .buttonStyle(.bordered).controlSize(.small)
                    Button("试听关闭") { N60SoundEngine.shared.playModeCue(for: .normal, force: true) }
                        .buttonStyle(.bordered).controlSize(.small)
                }

                Button {
                    showAudioImporter = true
                } label: {
                    HStack {
                        Label("导入音频 (.wav / .mp3)", systemImage: "folder.badge.plus")
                        Spacer()
                        if let name = customFileName {
                            Text(name)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }

                if let msg = importMessage {
                    Text(msg)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("音频反馈")
        } footer: {
            Text("非打断混音播放，切换模式时不会暂停当前音乐。")
        }
    }

    // MARK: - 3. Hardware Switches

    private var hardwareSettingsSection: some View {
        Section("耳机功能") {
            Toggle(isOn: Binding(
                get: { ble.wearDetectionEnabled },
                set: { ble.setWearDetection($0) }
            )) {
                HStack(spacing: 12) {
                    AppleIconBadge(symbol: "ear", color: .blue)
                    Text("自动人耳检测")
                }
            }

            Toggle(isOn: Binding(
                get: { ble.gameModeEnabled },
                set: { ble.setGameMode($0) }
            )) {
                HStack(spacing: 12) {
                    AppleIconBadge(symbol: "gamecontroller.fill", color: .purple)
                    Text("低延迟游戏模式")
                }
            }

            Toggle(isOn: Binding(
                get: { ble.sleepModeEnabled },
                set: { ble.setSleepMode($0) }
            )) {
                HStack(spacing: 12) {
                    AppleIconBadge(symbol: "moon.fill", color: .indigo)
                    Text("睡眠模式（屏蔽误触）")
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("左右声道平衡")
                    Spacer()
                    Text(balanceLabel(ble.channelBalance))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { Double(ble.channelBalance) },
                        set: { ble.channelBalance = Int($0.rounded()) }
                    ),
                    in: 0...100,
                    step: 1
                ) { editing in
                    if !editing {
                        ble.setChannelBalance(ble.channelBalance)
                    }
                }
                if ble.channelBalance != 50 {
                    Button("恢复居中 (50)") { ble.setChannelBalance(50) }
                        .font(.caption)
                }
            }
        }
    }

    // MARK: - 4. Smart Automations

    private var smartAutomationsSection: some View {
        Section {
            Toggle(isOn: $autoTransparencyOnCall) {
                HStack(spacing: 12) {
                    AppleIconBadge(symbol: "phone.fill", color: .green)
                    Text("通话自动切通透")
                }
            }
            .onChange(of: autoTransparencyOnCall) { _, val in
                N60SharedState.shared.autoTransparencyOnCall = val
            }

            Toggle(isOn: $lowBatteryAlertsEnabled) {
                HStack(spacing: 12) {
                    AppleIconBadge(symbol: "battery.25percent", color: .red)
                    Text("低电量提醒")
                }
            }
            .onChange(of: lowBatteryAlertsEnabled) { _, val in
                N60SharedState.shared.lowBatteryAlertsEnabled = val
                if val { smart.requestNotificationPermission() }
            }
        } header: {
            Text("智能体验")
        } footer: {
            Text("接听电话时自动切换通透模式减轻听诊器效应；挂断后自动恢复。耳机 < 15% 或充电仓 < 20% 推送提醒。")
        }
    }

    // MARK: - 5. Diagnostics Sub-Page

    private var diagnosticsLinkSection: some View {
        Section {
            NavigationLink {
                N60DiagnosticsView()
            } label: {
                HStack(spacing: 12) {
                    AppleIconBadge(symbol: "waveform.path.ecg", color: .gray)
                    Text("蓝牙协议诊断")
                    Spacer()
                    Text(ble.writeModeDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func balanceLabel(_ value: Int) -> String {
        if value == 50 { return "居中" }
        if value < 50 { return "偏左 \(50 - value)" }
        return "偏右 \(value - 50)"
    }
}

private struct N60DiagnosticsView: View {
    @EnvironmentObject var ble: N60BLEManager
    @State private var copied = false

    var body: some View {
        List {
            Section("连接信息") {
                LabeledContent("状态", value: ble.connectionState.title)
                LabeledContent("写入通道", value: ble.writeModeDescription)
                if let rssi = ble.currentRSSI {
                    LabeledContent("信号强度", value: "\(rssi) dBm")
                }
            }

            Section("收发日志（\(ble.logs.count)）") {
                if ble.logs.isEmpty {
                    Text("暂无日志")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(ble.logs, id: \.self) { line in
                        Text(line)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
            }
        }
        .navigationTitle("蓝牙协议诊断")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(copied ? "已复制" : "复制日志") {
                    UIPasteboard.general.string = ble.logs.joined(separator: "\n")
                    copied = true
                }
            }
        }
    }
}
