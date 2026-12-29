import ActivityKit
import WidgetKit
import SwiftUI

struct N60LiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: N60LiveActivityAttributes.self) { context in
            // Lock Screen / Notification Center persistent banner ("大长条持续通知")
            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(accentColor(for: context.state).opacity(0.18))
                            .frame(width: 34, height: 34)
                        Image(systemName: context.state.isConversationMode ? "cup.and.saucer.fill" : context.state.mode.mainMode.symbolName)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(accentColor(for: context.state))
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.attributes.deviceName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(statusSubtitle(for: context.state))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    HStack(spacing: 8) {
                        compactBatteryBadge(label: "L", value: context.state.leftBattery)
                        compactBatteryBadge(label: "R", value: context.state.rightBattery)
                        compactBatteryBadge(label: "仓", value: context.state.caseBattery)
                    }
                }

                HStack(spacing: 8) {
                    linkButton(
                        title: "降噪",
                        symbol: "ear.badge.waveform",
                        active: !context.state.isConversationMode && context.state.mode.mainMode == .anc,
                        activeColor: .blue,
                        url: "n60pods://mode/anc"
                    )
                    linkButton(
                        title: "通透",
                        symbol: "waveform.and.person.filled",
                        active: !context.state.isConversationMode && context.state.mode.mainMode == .transparency,
                        activeColor: .cyan,
                        url: "n60pods://mode/transparency"
                    )
                    linkButton(
                        title: "正常",
                        symbol: "airpodspro",
                        active: !context.state.isConversationMode && context.state.mode.mainMode == .normal,
                        activeColor: .gray,
                        url: "n60pods://mode/normal"
                    )
                    linkButton(
                        title: "对话",
                        symbol: "cup.and.saucer.fill",
                        active: context.state.isConversationMode,
                        activeColor: .orange,
                        url: "n60pods://mode/conversation"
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
                        linkButton(
                            title: "降噪",
                            symbol: "ear.badge.waveform",
                            active: !context.state.isConversationMode && context.state.mode.mainMode == .anc,
                            activeColor: .blue,
                            url: "n60pods://mode/anc"
                        )
                        linkButton(
                            title: "通透",
                            symbol: "waveform.and.person.filled",
                            active: !context.state.isConversationMode && context.state.mode.mainMode == .transparency,
                            activeColor: .cyan,
                            url: "n60pods://mode/transparency"
                        )
                        linkButton(
                            title: "正常",
                            symbol: "airpodspro",
                            active: !context.state.isConversationMode && context.state.mode.mainMode == .normal,
                            activeColor: .gray,
                            url: "n60pods://mode/normal"
                        )
                        linkButton(
                            title: "对话",
                            symbol: "cup.and.saucer.fill",
                            active: context.state.isConversationMode,
                            activeColor: .orange,
                            url: "n60pods://mode/conversation"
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
                    .font(.caption2.weight(.bold).monospacedDigit())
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
        case .normal: return .gray
        }
    }

    private func statusSubtitle(for state: N60LiveActivityAttributes.ContentState) -> String {
        if !state.isConnected { return "未连接" }
        return state.isConversationMode ? "对话模式 · 人声增强" : "已连接 · \(state.mode.displayTitle)"
    }

    private func formatPct(_ value: Int?) -> String {
        value.map { "\($0)%" } ?? "--"
    }

    private func compactBatteryBadge(label: String, value: Int?) -> some View {
        VStack(spacing: 1) {
            Text(formatPct(value))
                .font(.caption2.weight(.bold).monospacedDigit())
                .foregroundStyle((value ?? 100) <= 20 ? .red : .primary)
            Text(label)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }

    private func linkButton(title: String, symbol: String, active: Bool, activeColor: Color, url: String) -> some View {
        Link(destination: URL(string: url)!) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.caption2.weight(.semibold))
                Text(title)
                    .font(.caption2.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(active ? activeColor : Color.secondary.opacity(0.18))
            .foregroundStyle(active ? .white : .primary)
            .clipShape(Capsule())
        }
    }
}
