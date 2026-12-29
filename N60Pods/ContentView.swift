import SwiftUI
import UIKit

struct ContentView: View {
    @EnvironmentObject private var ble: N60BLEManager
    @State private var showDebugLogs = false

    private let impact = UIImpactFeedbackGenerator(style: .medium)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    headerCard
                    batterySection
                    modeSwitcherCard
                    detailControlsCard
                    debugLogSection
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 32)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("N60Pods")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        impact.impactOccurred()
                        ble.refreshStatus()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
        }
    }

    private var headerCard: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(statusColor.opacity(0.16))
                    .frame(width: 48, height: 48)
                Image(systemName: "airpodspro")
                    .font(.title2)
                    .foregroundStyle(statusColor)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(ble.deviceName)
                    .font(.headline)
                HStack(spacing: 6) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 8, height: 8)
                    Text(ble.connectionState.title)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if ble.connectionState == .connected {
                        Text("· \(ble.modeState.displayTitle)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Spacer()

            Button {
                impact.impactOccurred()
                if ble.connectionState == .connected {
                    ble.disconnect()
                } else {
                    ble.startAutoConnect()
                }
            } label: {
                Text(ble.connectionState == .connected ? "断开" : "连接")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(statusColor.opacity(0.15))
                    .foregroundStyle(statusColor)
                    .clipShape(Capsule())
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var batterySection: some View {
        HStack(spacing: 12) {
            BatteryRingCard(title: "左耳", symbol: "l.circle.fill", level: ble.batteryState.left)
            BatteryRingCard(title: "右耳", symbol: "r.circle.fill", level: ble.batteryState.right)
            BatteryRingCard(title: "充电仓", symbol: "case.fill", level: ble.batteryState.caseLevel)
        }
    }

    private var modeSwitcherCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("噪声控制")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                modePill(mode: .anc, target: .ancAdaptive)
                modePill(mode: .normal, target: .normal)
                modePill(mode: .transparency, target: .transparencyDefault)
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func modePill(mode: N60Protocol.MainMode, target: N60Protocol.ModeState) -> some View {
        let selected = ble.modeState.mainMode == mode
        return Button {
            impact.impactOccurred()
            ble.setMode(target)
        } label: {
            VStack(spacing: 8) {
                Image(systemName: mode.symbolName)
                    .font(.title2)
                Text(mode.title)
                    .font(.subheadline.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(selected ? Color.accentColor : Color(.tertiarySystemGroupedBackground))
            .foregroundStyle(selected ? .white : .primary)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var detailControlsCard: some View {
        if ble.modeState.mainMode == .anc {
            VStack(alignment: .leading, spacing: 14) {
                Text("降噪场景")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 10)], spacing: 10) {
                    ForEach(N60Protocol.ANCScene.allCases) { scene in
                        let isSelected = ble.modeState.scene == scene.rawValue
                        Button {
                            impact.impactOccurred()
                            let level: UInt8 = scene.supportsStrength ? min(2, ble.modeState.level) : 0x00
                            ble.setMode(N60Protocol.ModeState(mainMode: .anc, scene: scene.rawValue, level: level))
                        } label: {
                            Text(scene.title)
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(isSelected ? Color.accentColor.opacity(0.18) : Color(.tertiarySystemGroupedBackground))
                                .foregroundStyle(isSelected ? Color.accentColor : .primary)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(isSelected ? Color.accentColor : .clear, lineWidth: 1.5)
                                )
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }

                if let currentScene = N60Protocol.ANCScene(rawValue: ble.modeState.scene),
                   currentScene.supportsStrength {
                    Divider()
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("降噪深度")
                                .font(.subheadline)
                            Spacer()
                            Text("\(Int(ble.modeState.level) + 1) / 3 档")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                        }
                        Picker("降噪深度", selection: Binding(
                            get: { Int(ble.modeState.level) },
                            set: { newVal in
                                impact.impactOccurred()
                                ble.setMode(N60Protocol.ModeState(
                                    mainMode: .anc,
                                    scene: currentScene.rawValue,
                                    level: UInt8(max(0, min(2, newVal)))
                                ))
                            }
                        )) {
                            Text("轻度 (1档)").tag(0)
                            Text("均衡 (2档)").tag(1)
                            Text("深度 (3档)").tag(2)
                        }
                        .pickerStyle(.segmented)
                    }
                }
            }
            .padding(16)
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        } else if ble.modeState.mainMode == .transparency {
            VStack(alignment: .leading, spacing: 14) {
                Text("通透选项")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)

                HStack(spacing: 10) {
                    ForEach(N60Protocol.TransparencySubMode.allCases) { sub in
                        let isSelected = ble.modeState.scene == sub.rawValue
                        Button {
                            impact.impactOccurred()
                            let level: UInt8 = (sub == .standard) ? max(1, min(6, ble.modeState.level == 0 ? 6 : ble.modeState.level)) : 0x00
                            ble.setMode(N60Protocol.ModeState(mainMode: .transparency, scene: sub.rawValue, level: level))
                        } label: {
                            Text(sub.title)
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(isSelected ? Color.accentColor.opacity(0.18) : Color(.tertiarySystemGroupedBackground))
                                .foregroundStyle(isSelected ? Color.accentColor : .primary)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(isSelected ? Color.accentColor : .clear, lineWidth: 1.5)
                                )
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }

                if ble.modeState.scene == N60Protocol.TransparencySubMode.standard.rawValue {
                    Divider()
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("环境声通透等级")
                                .font(.subheadline)
                            Spacer()
                            Text("\(max(1, min(6, Int(ble.modeState.level)))) / 6 档")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                        }
                        Slider(
                            value: Binding(
                                get: { Double(max(1, min(6, Int(ble.modeState.level)))) },
                                set: { newVal in
                                    let lvl = UInt8(Int(newVal.rounded()))
                                    if lvl != ble.modeState.level {
                                        impact.impactOccurred()
                                        ble.setMode(N60Protocol.ModeState(
                                            mainMode: .transparency,
                                            scene: N60Protocol.TransparencySubMode.standard.rawValue,
                                            level: lvl
                                        ))
                                    }
                                }
                            ),
                            in: 1...6,
                            step: 1
                        )
                    }
                }
            }
            .padding(16)
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private var debugLogSection: some View {
        DisclosureGroup("BLE 通信日志 (\(ble.logs.count))", isExpanded: $showDebugLogs) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(ble.logs.prefix(25).enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.top, 8)
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var statusColor: Color {
        switch ble.connectionState {
        case .connected: return .green
        case .scanning, .connecting: return .orange
        case .disconnected, .bluetoothOff: return .secondary
        }
    }
}

private struct BatteryRingCard: View {
    let title: String
    let symbol: String
    let level: Int?

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .stroke(Color(.tertiarySystemFill), lineWidth: 6)
                Circle()
                    .trim(from: 0, to: CGFloat(level ?? 0) / 100.0)
                    .stroke(ringColor, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(level.map { "\($0)%" } ?? "--")
                    .font(.system(.subheadline, design: .rounded).weight(.bold))
            }
            .frame(width: 58, height: 58)

            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var ringColor: Color {
        guard let l = level else { return .secondary }
        if l <= 20 { return .red }
        if l <= 40 { return .orange }
        return .green
    }
}
