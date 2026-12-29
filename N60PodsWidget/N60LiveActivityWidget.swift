import ActivityKit
import WidgetKit
import SwiftUI
import AppIntents

struct N60LiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: N60LiveActivityAttributes.self) { context in
            // Lock Screen / Notification Center persistent banner (native iOS translucent surface)
            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: context.state.isConversationMode ? "cup.and.saucer.fill" : "airpodspro")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(accentColor(for: context.state))
                        .frame(width: 32, height: 32)
                        .background(accentColor(for: context.state).opacity(0.14))
                        .clipShape(Circle())

                    VStack(alignment: .leading, spacing: 1) {
                        Text(context.attributes.deviceName)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Text(statusSubtitle(for: context.state))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    HStack(spacing: 10) {
                        batteryColumn(label: "L", value: context.state.leftBattery)
                        batteryColumn(label: "R", value: context.state.rightBattery)
                        batteryColumn(label: "仓", value: context.state.caseBattery)
                    }
                }

                HStack(spacing: 8) {
                    silentModeButton(
                        title: "降噪",
                        symbol: "ear.badge.waveform",
                        active: !context.state.isConversationMode && context.state.mode.mainMode == .anc,
                        activeColor: .blue,
                        intent: SetN60ModeIntent(preset: .ancAdaptive)
                    )
                    silentModeButton(
                        title: "关闭",
                        symbol: "airpodspro",
                        active: !context.state.isConversationMode && context.state.mode.mainMode == .normal,
                        activeColor: .secondary,
                        intent: SetN60ModeIntent(preset: .normal)
                    )
                    silentModeButton(
                        title: "通透",
                        symbol: "waveform.and.person.filled",
                        active: !context.state.isConversationMode && context.state.mode.mainMode == .transparency,
                        activeColor: .cyan,
                        intent: SetN60ModeIntent(preset: .transparency)
                    )
                    silentModeButton(
                        title: "对话",
                        symbol: "cup.and.saucer.fill",
                        active: context.state.isConversationMode,
                        activeColor: .orange,
                        intent: ToggleConversationModeIntent()
                    )
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Image(systemName: context.state.isConversationMode ? "cup.and.saucer.fill" : context.state.mode.mainMode.symbolName)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(accentColor(for: context.state))
                        Text(context.state.isConversationMode ? "对话" : context.state.mode.mainMode.title)
                            .font(.subheadline.weight(.semibold))
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    HStack(spacing: 8) {
                        Text("L \(formatPct(context.state.leftBattery))")
                        Text("R \(formatPct(context.state.rightBattery))")
                        Text("仓 \(formatPct(context.state.caseBattery))")
                    }
                    .font(.caption2.monospacedDigit().weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 8) {
                        silentModeButton(
                            title: "降噪",
                            symbol: "ear.badge.waveform",
                            active: !context.state.isConversationMode && context.state.mode.mainMode == .anc,
                            activeColor: .blue,
                            intent: SetN60ModeIntent(preset: .ancAdaptive)
                        )
                        silentModeButton(
                            title: "关闭",
                            symbol: "airpodspro",
                            active: !context.state.isConversationMode && context.state.mode.mainMode == .normal,
                            activeColor: .gray,
                            intent: SetN60ModeIntent(preset: .normal)
                        )
                        silentModeButton(
                            title: "通透",
                            symbol: "waveform.and.person.filled",
                            active: !context.state.isConversationMode && context.state.mode.mainMode == .transparency,
                            activeColor: .cyan,
                            intent: SetN60ModeIntent(preset: .transparency)
                        )
                        silentModeButton(
                            title: "对话",
                            symbol: "cup.and.saucer.fill",
                            active: context.state.isConversationMode,
                            activeColor: .orange,
                            intent: ToggleConversationModeIntent()
                        )
                    }
                    .padding(.top, 6)
                }
            } compactLeading: {
                Image(systemName: context.state.isConversationMode ? "cup.and.saucer.fill" : context.state.mode.mainMode.symbolName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(accentColor(for: context.state))
            } compactTrailing: {
                Text(formatPct(context.state.lowestBud))
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle((context.state.lowestBud ?? 100) <= 20 ? .red : .green)
            } minimal: {
                Image(systemName: context.state.isConversationMode ? "cup.and.saucer.fill" : context.state.mode.mainMode.symbolName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accentColor(for: context.state))
            }
            .keylineTint(accentColor(for: context.state))
        }
    }

    private func accentColor(for state: N60LiveActivityAttributes.ContentState) -> Color {
        if state.isConversationMode { return .orange }
        switch state.mode.mainMode {
        case .anc: return .blue
        case .transparency: return .cyan
        case .normal: return .secondary
        }
    }

    private func statusSubtitle(for state: N60LiveActivityAttributes.ContentState) -> String {
        if !state.isConnected { return "未连接" }
        return state.isConversationMode ? "对话模式 · 人声增强" : state.mode.displayTitle
    }

    private func formatPct(_ value: Int?) -> String {
        value.map { "\($0)%" } ?? "--"
    }

    private func batteryColumn(label: String, value: Int?) -> some View {
        VStack(spacing: 1) {
            Text(formatPct(value))
                .font(.caption2.weight(.semibold).monospacedDigit())
                .foregroundStyle((value ?? 100) <= 20 ? .red : .primary)
            Text(label)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }

    private func silentModeButton<I: LiveActivityIntent>(
        title: String,
        symbol: String,
        active: Bool,
        activeColor: Color,
        intent: I
    ) -> some View {
        Button(intent: intent) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.caption2.weight(.semibold))
                Text(title)
                    .font(.caption2.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(active ? activeColor : Color.secondary.opacity(0.16))
            .foregroundStyle(active ? .white : .primary)
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
