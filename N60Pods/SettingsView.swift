import SwiftUI
import UniformTypeIdentifiers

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
    @State private var showDebugLogs: Bool = false

    var body: some View {
        NavigationStack {
            Form {
                customSoundSection
                nativePromptVolumeSection
                hardwareSettingsSection
                smartAutomationsSection
                debugLogSection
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

    // MARK: - 1. Custom Mode-Switch Prompt Sound Engine

    private var customSoundSection: some View {
        Section {
            Toggle("启用自定义切换提示音", isOn: $customSoundEnabled)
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

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("提示音音量")
                        Spacer()
                        Text("\(Int(customSoundVolume * 100))%")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Slider(value: $customSoundVolume, in: 0.1...1.0, step: 0.05) { editing in
                        if !editing {
                            N60SharedState.shared.customSoundVolume = Float(customSoundVolume)
                            N60SoundEngine.shared.playModeCue(for: .anc, force: true)
                        }
                    }
                }

                HStack(spacing: 10) {
                    Button("试听降噪") {
                        N60SoundEngine.shared.playModeCue(for: .anc, force: true)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("试听通透") {
                        N60SoundEngine.shared.playModeCue(for: .transparency, force: true)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("试听正常") {
                        N60SoundEngine.shared.playModeCue(for: .normal, force: true)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Button {
                    showAudioImporter = true
                } label: {
                    HStack {
                        Label("导入自定义音频 (.wav / .mp3)", systemImage: "folder.badge.plus")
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
            Text("自定义提示音（替代原生人声）")
        } footer: {
            Text("使用非打断混音播放，切换降噪/通透时不会暂停音乐。配合下方将耳机原生提示音音量调到最低（0~1）体验最佳。")
        }
    }

    // MARK: - 2. Native Firmware Prompt Volume (0x1D)

    private var nativePromptVolumeSection: some View {
        Section {
            HStack {
                Text("当前硬件回报值")
                Spacer()
                Text("\(ble.promptVolume) / \(ble.promptVolumeMax)")
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(ble.promptVolume <= 1 ? .green : .primary)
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
            Text("耳机原生提示音音量（指令 0x1D）")
        } footer: {
            Text("官方 App 仅开放 4/6/8/最大 四个档位。N60Pods 直接开放 0~15 全范围写入，并在写入后自动回读验证固件实际生效值。")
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
                .background(active ? Color.accentColor : Color(.tertiarySystemGroupedBackground))
                .foregroundStyle(active ? .white : .primary)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 3. Hardware Settings (0x2C Wear Detection & 0x16 Channel Balance)

    private var hardwareSettingsSection: some View {
        Section("耳机硬件开关") {
            Toggle("入耳佩戴检测 (0x2C)", isOn: Binding(
                get: { ble.wearDetectionEnabled },
                set: { ble.setWearDetection($0) }
            ))

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("左右声道平衡 (0x16)")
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
                    Button("恢复居中 (50)") {
                        ble.setChannelBalance(50)
                    }
                    .font(.caption)
                }
            }
        }
    }

    // MARK: - 4. Smart Automations

    private var smartAutomationsSection: some View {
        Section {
            Toggle("通话自动切通透（CallKit）", isOn: $autoTransparencyOnCall)
                .onChange(of: autoTransparencyOnCall) { _, val in
                    N60SharedState.shared.autoTransparencyOnCall = val
                }

            Toggle("低电量本地推送提醒", isOn: $lowBatteryAlertsEnabled)
                .onChange(of: lowBatteryAlertsEnabled) { _, val in
                    N60SharedState.shared.lowBatteryAlertsEnabled = val
                    if val {
                        smart.requestNotificationPermission()
                    }
                }

            Toggle("灵动岛 / 锁屏实时控制", isOn: Binding(
                get: { smart.isLiveActivityRunning },
                set: { enabled in
                    if enabled {
                        smart.startLiveActivity()
                    } else {
                        smart.endLiveActivity()
                    }
                }
            ))
        } header: {
            Text("智能体验")
        } footer: {
            Text("接听电话/微信语音时自动切至通透模式减轻听诊器效应，挂断后自动恢复原降噪。耳机 < 15% 或充电仓 < 20% 时推送提醒。")
        }
    }

    // MARK: - 5. BLE Debug Log

    private var debugLogSection: some View {
        Section {
            DisclosureGroup("蓝牙协议调试日志（\(ble.logs.count)）", isExpanded: $showDebugLogs) {
                if ble.logs.isEmpty {
                    Text("暂无日志")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(ble.logs.prefix(35), id: \.self) { line in
                        Text(line)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
            }
        }
    }

    private func balanceLabel(_ value: Int) -> String {
        if value == 50 { return "居中 (50)" }
        if value < 50 { return "偏左 \(50 - value)" }
        return "偏右 \(value - 50)"
    }
}
