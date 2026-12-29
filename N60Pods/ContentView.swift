import SwiftUI
import UIKit

struct ContentView: View {
    @EnvironmentObject var ble: N60BLEManager
    @EnvironmentObject var smart: N60SmartFeatures

    var body: some View {
        TabView {
            N60HomeView()
                .tabItem {
                    Label("耳机", systemImage: "airpodspro")
                }

            FinderView()
                .tabItem {
                    Label("查找", systemImage: "location.viewfinder")
                }

            SettingsView()
                .tabItem {
                    Label("设置", systemImage: "gearshape.fill")
                }
        }
    }
}

private struct N60HomeView: View {
    @EnvironmentObject var ble: N60BLEManager
    @EnvironmentObject var smart: N60SmartFeatures

    @Namespace private var modePillNamespace
    @State private var selectedANCScene: N60Protocol.ANCScene = .adaptive
    @State private var selectedANCLevel: Int = 2
    @State private var selectedTransSub: N60Protocol.TransparencySubMode = .standard
    @State private var selectedTransLevel: Int = 6

    var body: some View {
        NavigationStack {
            List {
                // 1. Apple AirPods-style Hero Header + 3-Battery Row (borderless, airy)
                Section {
                    VStack(spacing: 18) {
                        heroVisual
                        batteryStrip
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                }

                // 2. Native AirPods Noise Control Pill Bar
                Section {
                    VStack(spacing: 14) {
                        airPodsModeSegmentedBar

                        if ble.modeState.mainMode == .anc {
                            ancSubControls
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        } else if ble.modeState.mainMode == .transparency {
                            transparencySubControls
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                    .padding(.vertical, 6)
                    .animation(.spring(response: 0.32, dampingFraction: 0.84), value: ble.modeState.mainMode)
                } header: {
                    Text("噪声控制")
                }

                // 3. Native iOS Settings Quick Controls
                Section {
                    Toggle(isOn: Binding(
                        get: { ble.isConversationMode },
                        set: { _ in
                            haptic(.medium)
                            Task { _ = await ble.toggleConversationMode() }
                        }
                    )) {
                        HStack(spacing: 12) {
                            AppleIconBadge(symbol: "cup.and.saucer.fill", color: .orange)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("对话感知 / 咖啡模式")
                                    .font(.body)
                                Text("暂停媒体并开启人声增强通透")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    Toggle(isOn: Binding(
                        get: { smart.isLiveActivityRunning },
                        set: { enabled in
                            haptic(.light)
                            if enabled {
                                smart.startLiveActivity()
                            } else {
                                smart.endLiveActivity()
                            }
                        }
                    )) {
                        HStack(spacing: 12) {
                            AppleIconBadge(symbol: "platter.filled.top.and.arrow.up.iphone", color: .blue)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("灵动岛与锁屏控制")
                                    .font(.body)
                                Text("在锁屏和灵动岛原地切换，不跳转 App")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: {
                    Text("快捷控制")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("耳机")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        haptic(.light)
                        if ble.connectionState == .connected {
                            ble.refreshStatus()
                        } else {
                            ble.startAutoConnect()
                        }
                    } label: {
                        Image(systemName: ble.connectionState == .connected ? "arrow.clockwise" : "dot.radiowaves.left.and.right")
                    }
                }
            }
            .onChange(of: ble.modeState) { _, newValue in
                syncLocalControls(from: newValue)
            }
            .onAppear {
                syncLocalControls(from: ble.modeState)
            }
        }
    }

    // MARK: - Apple AirPods Hero Visual

    private var heroVisual: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [statusTint.opacity(0.16), statusTint.opacity(0.0)],
                            center: .center,
                            startRadius: 12,
                            endRadius: 68
                        )
                    )
                    .frame(width: 136, height: 136)

                Image(systemName: "airpodspro")
                    .font(.system(size: 56, weight: .light))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(ble.connectionState == .connected ? .primary : .secondary)
            }

            Text(ble.deviceName)
                .font(.title3.weight(.semibold))

            HStack(spacing: 6) {
                Circle()
                    .fill(statusTint)
                    .frame(width: 7, height: 7)
                Text(connectionSubtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .onTapGesture {
                if ble.connectionState != .connected {
                    ble.startAutoConnect()
                }
            }
        }
    }

    private var batteryStrip: some View {
        HStack(spacing: 24) {
            AirPodsBatteryRing(label: "左耳", level: ble.batteryState.left)
            AirPodsBatteryRing(label: "右耳", level: ble.batteryState.right)
            AirPodsBatteryRing(label: "充电仓", level: ble.batteryState.caseLevel)
        }
        .padding(.horizontal, 12)
    }

    // MARK: - AirPods 3-Pill Sliding Noise Control Bar

    private var airPodsModeSegmentedBar: some View {
        HStack(spacing: 4) {
            ForEach([N60Protocol.MainMode.anc, .normal, .transparency], id: \.self) { mode in
                let isSelected = (ble.modeState.mainMode == mode)
                Button {
                    haptic(.light)
                    switch mode {
                    case .anc:
                        let lvl = UInt8(selectedANCScene.supportsStrength ? selectedANCLevel : 0)
                        ble.setMode(.init(mainMode: .anc, scene: selectedANCScene.rawValue, level: lvl))
                    case .normal:
                        ble.setMode(.normal)
                    case .transparency:
                        let lvl = UInt8(selectedTransSub == .standard ? selectedTransLevel : 0)
                        ble.setMode(.init(mainMode: .transparency, scene: selectedTransSub.rawValue, level: lvl))
                    }
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: mode.symbolName)
                            .font(.system(size: 20, weight: .medium))
                        Text(mode.title)
                            .font(.caption.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color(.systemBackground))
                                .shadow(color: .black.opacity(0.08), radius: 6, y: 2)
                                .matchedGeometryEffect(id: "modePill", in: modePillNamespace)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Color(.tertiarySystemFill))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: - Inline ANC & Transparency Refinements

    private var ancSubControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(N60Protocol.ANCScene.allCases) { scene in
                        let selected = (selectedANCScene == scene)
                        Button {
                            haptic(.light)
                            selectedANCScene = scene
                            let lvl = UInt8(scene.supportsStrength ? selectedANCLevel : 0)
                            ble.setMode(.init(mainMode: .anc, scene: scene.rawValue, level: lvl))
                        } label: {
                            Text(scene.title)
                                .font(.footnote.weight(.medium))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(selected ? Color.accentColor : Color(.tertiarySystemFill))
                                .foregroundStyle(selected ? .white : .primary)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if selectedANCScene.supportsStrength {
                HStack {
                    Text("降噪深度")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("深度", selection: $selectedANCLevel) {
                        Text("轻度").tag(0)
                        Text("均衡").tag(1)
                        Text("深度").tag(2)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 180)
                    .onChange(of: selectedANCLevel) { _, newLvl in
                        haptic(.light)
                        ble.setMode(.init(mainMode: .anc, scene: selectedANCScene.rawValue, level: UInt8(newLvl)))
                    }
                }
            }
        }
    }

    private var transparencySubControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("通透模式", selection: $selectedTransSub) {
                ForEach(N60Protocol.TransparencySubMode.allCases) { sub in
                    Text(sub.title).tag(sub)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: selectedTransSub) { _, newSub in
                haptic(.light)
                let lvl = UInt8(newSub == .standard ? selectedTransLevel : 0)
                ble.setMode(.init(mainMode: .transparency, scene: newSub.rawValue, level: lvl))
            }

            if selectedTransSub == .standard {
                HStack(spacing: 12) {
                    Text("通透强度")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Slider(
                        value: Binding(
                            get: { Double(selectedTransLevel) },
                            set: { selectedTransLevel = Int($0.rounded()) }
                        ),
                        in: 1...6,
                        step: 1
                    ) { editing in
                        if !editing {
                            ble.setMode(.init(
                                mainMode: .transparency,
                                scene: N60Protocol.TransparencySubMode.standard.rawValue,
                                level: UInt8(selectedTransLevel)
                            ))
                        }
                    }
                    Text("\(selectedTransLevel)")
                        .font(.footnote.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 18)
                }
            }
        }
    }

    private var statusTint: Color {
        switch ble.connectionState {
        case .connected: return .green
        case .scanning, .connecting: return .orange
        case .disconnected, .bluetoothOff: return .secondary
        }
    }

    private var connectionSubtitle: String {
        if ble.connectionState == .connected {
            return "已连接 · \(ble.modeState.displayTitle)"
        }
        return "\(ble.connectionState.title) · 轻点重连"
    }

    private func haptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }

    private func syncLocalControls(from state: N60Protocol.ModeState) {
        if state.mainMode == .anc, let scene = N60Protocol.ANCScene(rawValue: state.scene) {
            selectedANCScene = scene
            if scene.supportsStrength {
                selectedANCLevel = max(0, min(2, Int(state.level)))
            }
        } else if state.mainMode == .transparency {
            if let sub = N60Protocol.TransparencySubMode(rawValue: state.scene) {
                selectedTransSub = sub
                if sub == .standard {
                    selectedTransLevel = max(1, min(6, Int(state.level)))
                }
            }
        }
    }
}

struct AirPodsBatteryRing: View {
    let label: String
    let level: Int?

    private var progress: CGFloat {
        CGFloat(max(0, min(100, level ?? 0))) / 100.0
    }

    private var ringColor: Color {
        guard let lvl = level else { return .secondary.opacity(0.3) }
        if lvl <= 20 { return .red }
        if lvl <= 35 { return .orange }
        return .green
    }

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle()
                    .stroke(Color(.tertiarySystemFill), lineWidth: 5)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(ringColor, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.35), value: progress)

                Text(level.map { "\($0)%" } ?? "--")
                    .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
            }
            .frame(width: 58, height: 58)

            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}

struct AppleIconBadge: View {
    let symbol: String
    let color: Color

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 29, height: 29)
            .background(color.gradient)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}
