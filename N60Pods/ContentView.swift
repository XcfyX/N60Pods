import SwiftUI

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
                    Label("设置", systemImage: "slider.horizontal.3")
                }
        }
    }
}

private struct N60HomeView: View {
    @EnvironmentObject var ble: N60BLEManager
    @EnvironmentObject var smart: N60SmartFeatures

    @State private var selectedANCScene: N60Protocol.ANCScene = .adaptive
    @State private var selectedANCLevel: Int = 2
    @State private var selectedTransSub: N60Protocol.TransparencySubMode = .standard
    @State private var selectedTransLevel: Int = 6

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    headerCard
                    batteryCard
                    conversationModeCard
                    modeSwitcherCard
                    if ble.modeState.mainMode == .anc {
                        ancDetailCard
                    } else if ble.modeState.mainMode == .transparency {
                        transparencyDetailCard
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("N60Pods")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        smart.toggleLiveActivity()
                    } label: {
                        Label(
                            smart.isLiveActivityRunning ? "灵动岛运行中" : "开启灵动岛",
                            systemImage: smart.isLiveActivityRunning ? "pill.fill" : "pill"
                        )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(smart.isLiveActivityRunning ? .blue : .secondary)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        ble.refreshStatus()
                    } label: {
                        Image(systemName: "arrow.clockwise")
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

    private var headerCard: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(statusColor.opacity(0.16))
                    .frame(width: 54, height: 54)
                Image(systemName: "airpodspro")
                    .font(.system(size: 25, weight: .semibold))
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
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                    }
                }
            }

            Spacer()

            Button {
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
                    .background(ble.connectionState == .connected ? Color(.secondarySystemFill) : Color.accentColor)
                    .foregroundStyle(ble.connectionState == .connected ? Color.primary : Color.white)
                    .clipShape(Capsule())
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var batteryCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("实时电量")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if let rssi = ble.currentRSSI {
                    Label("\(rssi) dBm", systemImage: "antenna.radiowaves.left.and.right")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 14) {
                BatteryRingView(title: "左耳", symbol: "l.circle.fill", level: ble.batteryState.left)
                BatteryRingView(title: "右耳", symbol: "r.circle.fill", level: ble.batteryState.right)
                BatteryRingView(title: "充电仓", symbol: "case.fill", level: ble.batteryState.caseLevel)
            }
        }
        .padding(18)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var conversationModeCard: some View {
        Button {
            Task {
                _ = await ble.toggleConversationMode()
            }
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(ble.isConversationMode ? Color.white.opacity(0.22) : Color.orange.opacity(0.16))
                        .frame(width: 46, height: 46)
                    Image(systemName: "cup.and.saucer.fill")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(ble.isConversationMode ? .white : .orange)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(ble.isConversationMode ? "对话模式已开启 · 点击恢复" : "一键对话 / 咖啡模式")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(ble.isConversationMode ? .white : .primary)
                    Text(ble.isConversationMode ? "已暂停媒体并开启人声增强通透" : "暂停音乐 + 切人声增强通透，再按自动恢复降噪与播放")
                        .font(.caption)
                        .foregroundStyle(ble.isConversationMode ? .white.opacity(0.85) : .secondary)
                        .multilineTextAlignment(.leading)
                }

                Spacer()

                Image(systemName: ble.isConversationMode ? "checkmark.circle.fill" : "chevron.right")
                    .font(.headline)
                    .foregroundStyle(ble.isConversationMode ? .white : .secondary)
            }
            .padding(16)
            .background(
                ble.isConversationMode
                    ? AnyShapeStyle(LinearGradient(colors: [.orange, .pink], startPoint: .leading, endPoint: .trailing))
                    : AnyShapeStyle(Color(.secondarySystemGroupedBackground))
            )
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var modeSwitcherCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("噪声控制")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                ForEach([N60Protocol.MainMode.anc, .normal, .transparency], id: \.self) { mode in
                    let isSelected = (ble.modeState.mainMode == mode)
                    Button {
                        switch mode {
                        case .anc:
                            let levelByte = UInt8(selectedANCScene.supportsStrength ? selectedANCLevel : 0)
                            ble.setMode(.init(mainMode: .anc, scene: selectedANCScene.rawValue, level: levelByte))
                        case .normal:
                            ble.setMode(.normal)
                        case .transparency:
                            let lvl = UInt8(selectedTransSub == .standard ? selectedTransLevel : 0)
                            ble.setMode(.init(mainMode: .transparency, scene: selectedTransSub.rawValue, level: lvl))
                        }
                    } label: {
                        VStack(spacing: 8) {
                            Image(systemName: mode.symbolName)
                                .font(.title2.weight(.semibold))
                            Text(mode.title)
                                .font(.subheadline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(isSelected ? Color.accentColor : Color(.tertiarySystemGroupedBackground))
                        .foregroundStyle(isSelected ? .white : .primary)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(18)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var ancDetailCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("降噪场景")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 10)], spacing: 10) {
                ForEach(N60Protocol.ANCScene.allCases) { scene in
                    let isSelected = (selectedANCScene == scene)
                    Button {
                        selectedANCScene = scene
                        let lvl = UInt8(scene.supportsStrength ? selectedANCLevel : 0)
                        ble.setMode(.init(mainMode: .anc, scene: scene.rawValue, level: lvl))
                    } label: {
                        Text(scene.title)
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(isSelected ? Color.accentColor.opacity(0.18) : Color(.tertiarySystemGroupedBackground))
                            .foregroundStyle(isSelected ? Color.accentColor : .primary)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(isSelected ? Color.accentColor : .clear, lineWidth: 1.5)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
            }

            if selectedANCScene.supportsStrength {
                Divider()
                HStack {
                    Text("降噪深度")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("深度", selection: $selectedANCLevel) {
                        Text("1 档").tag(0)
                        Text("2 档").tag(1)
                        Text("3 档").tag(2)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 190)
                    .onChange(of: selectedANCLevel) { _, newLvl in
                        ble.setMode(.init(mainMode: .anc, scene: selectedANCScene.rawValue, level: UInt8(newLvl)))
                    }
                }
            }
        }
        .padding(18)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var transparencyDetailCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("通透细调")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)

            Picker("通透模式", selection: $selectedTransSub) {
                ForEach(N60Protocol.TransparencySubMode.allCases) { sub in
                    Text(sub.title).tag(sub)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: selectedTransSub) { _, newSub in
                let lvl = UInt8(newSub == .standard ? selectedTransLevel : 0)
                ble.setMode(.init(mainMode: .transparency, scene: newSub.rawValue, level: lvl))
            }

            if selectedTransSub == .standard {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("通透等级")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(selectedTransLevel) / 6")
                            .font(.subheadline.monospacedDigit().weight(.semibold))
                    }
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
                }
            }
        }
        .padding(18)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var statusColor: Color {
        switch ble.connectionState {
        case .connected: return .green
        case .scanning, .connecting: return .orange
        case .disconnected, .bluetoothOff: return .secondary
        }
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

struct BatteryRingView: View {
    let title: String
    let symbol: String
    let level: Int?

    private var progress: CGFloat {
        CGFloat(max(0, min(100, level ?? 0))) / 100.0
    }

    private var ringColor: Color {
        guard let lvl = level else { return .secondary.opacity(0.35) }
        if lvl <= 20 { return .red }
        if lvl <= 40 { return .orange }
        return .green
    }

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .stroke(Color.secondary.opacity(0.18), lineWidth: 7)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(ringColor, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.35), value: progress)

                VStack(spacing: 2) {
                    Image(systemName: symbol)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(level.map { "\($0)%" } ?? "--")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                }
            }
            .frame(width: 78, height: 78)

            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}
