import WidgetKit
import SwiftUI
import AppIntents

@main
struct N60PodsWidgetBundle: WidgetBundle {
    var body: some Widget {
        N60BatteryWidget()
        N60LiveActivityWidget()
        if #available(iOS 18.0, *) {
            N60CycleModeControl()
            N60ANCControl()
            N60TransparencyControl()
            N60ConversationControl()
        }
    }
}

// MARK: - Home & Lock Screen Battery Widget

struct N60WidgetEntry: TimelineEntry {
    let date: Date
    let battery: N60Protocol.BatteryState
    let mode: N60Protocol.ModeState
    let isConnected: Bool
}

struct N60BatteryProvider: TimelineProvider {
    func placeholder(in context: Context) -> N60WidgetEntry {
        N60WidgetEntry(
            date: Date(),
            battery: .init(left: 100, right: 100, caseLevel: 98),
            mode: .ancAdaptive,
            isConnected: true
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (N60WidgetEntry) -> Void) {
        completion(currentEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<N60WidgetEntry>) -> Void) {
        let entry = currentEntry()
        let next = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date().addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }

    private func currentEntry() -> N60WidgetEntry {
        N60WidgetEntry(
            date: Date(),
            battery: N60SharedState.shared.batteryState,
            mode: N60SharedState.shared.modeState,
            isConnected: N60SharedState.shared.isConnected
        )
    }
}

struct N60BatteryWidgetView: View {
    let entry: N60WidgetEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "airpodspro")
                    .foregroundStyle(entry.isConnected ? .green : .secondary)
                Text("QCY N60")
                    .font(.caption.weight(.bold))
                Spacer()
                Text(entry.mode.mainMode.title)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.18))
                    .clipShape(Capsule())
            }

            HStack(spacing: 8) {
                miniRing(label: "L", value: entry.battery.left)
                miniRing(label: "R", value: entry.battery.right)
                miniRing(label: "仓", value: entry.battery.caseLevel)
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }

    private func miniRing(label: String, value: Int?) -> some View {
        VStack(spacing: 4) {
            ZStack {
                Circle()
                    .stroke(Color.secondary.opacity(0.25), lineWidth: 4)
                Circle()
                    .trim(from: 0, to: CGFloat(value ?? 0) / 100.0)
                    .stroke((value ?? 0) <= 20 ? Color.red : Color.green, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(value.map { "\($0)" } ?? "--")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
            }
            .frame(width: 38, height: 38)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

struct N60BatteryWidget: Widget {
    let kind: String = "N60BatteryWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: N60BatteryProvider()) { entry in
            N60BatteryWidgetView(entry: entry)
        }
        .configurationDisplayName("N60 三电量")
        .description("查看 QCY N60 左耳、右耳与充电仓电量及当前降噪模式。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - iOS 18+ / iOS 27 Control Center Widgets

@available(iOS 18.0, *)
struct N60CycleModeControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.n60pods.control.cycle") {
            ControlWidgetButton(action: CycleN60ModeIntent()) {
                let mode = N60SharedState.shared.modeState
                Label(mode.mainMode.title, systemImage: mode.mainMode.symbolName)
            }
        }
        .displayName("N60 切换降噪")
        .description("在降噪、通透、正常之间一键循环切换。")
    }
}

@available(iOS 18.0, *)
struct N60ANCControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.n60pods.control.anc") {
            ControlWidgetButton(action: SetN60ModeIntent(preset: .ancAdaptive)) {
                Label("自适应降噪", systemImage: "ear.badge.waveform")
            }
        }
        .displayName("N60 自适应降噪")
        .description("一键开启 QCY N60 自适应降噪。")
    }
}

@available(iOS 18.0, *)
struct N60TransparencyControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.n60pods.control.transparency") {
            ControlWidgetButton(action: SetN60ModeIntent(preset: .transparency)) {
                Label("通透模式", systemImage: "waveform.and.person.filled")
            }
        }
        .displayName("N60 通透模式")
        .description("一键开启 QCY N60 通透模式。")
    }
}

@available(iOS 18.0, *)
struct N60ConversationControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.n60pods.control.conversation") {
            ControlWidgetButton(action: ToggleConversationModeIntent()) {
                let active = N60SharedState.shared.isConversationMode
                Label(active ? "退出对话" : "对话模式", systemImage: "cup.and.saucer.fill")
            }
        }
        .displayName("N60 对话模式")
        .description("一键暂停音乐并切人声增强通透；再按恢复降噪与播放。")
    }
}
