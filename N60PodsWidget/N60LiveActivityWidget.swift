import ActivityKit
import WidgetKit
import SwiftUI
import AppIntents

struct N60LiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: N60LiveActivityAttributes.self) { context in
            // Lock Screen / Banner Live Activity
            VStack(spacing: 12) {
                HStack {
                    HStack(spacing: 6) {
                        Image(systemName: context.state.mode.mainMode.symbolName)
                            .foregroundStyle(accentColor(for: context.state))
                        Text(context.attributes.deviceName)
                            .font(.subheadline.weight(.semibold))
                    }
                    Spacer()
                    Text(context.state.isConversationMode ? "对话模式" : context.state.mode.displayTitle)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(accentColor(for: context.state).opacity(0.2))
                        .foregroundStyle(accentColor(for: context.state))
                        .clipShape(Capsule())
                }

                HStack(spacing: 10) {
                    batteryPill(label: "L", value: context.state.leftBattery)
                    batteryPill(label: "R", value: context.state.rightBattery)
                    batteryPill(label: "仓", value: context.state.caseBattery)
                }

                HStack(spacing: 8) {
                    modeButton(
                        title: "降噪",
                        symbol: "ear.badge.waveform",
                        active: !context.state.isConversationMode && context.state.mode.mainMode == .anc,
                        intent: SetN60ModeIntent(preset: .ancAdaptive)
                    )
                    modeButton(
                        title: "通透",
                        symbol: "waveform.and.person.filled",
                        active: !context.state.isConversationMode && context.state.mode.mainMode == .transparency,
                        intent: SetN60ModeIntent(preset: .transparency)
                    )
                    modeButton(
                        title: "正常",
                        symbol: "airpodspro",
                        active: !context.state.isConversationMode && context.state.mode.mainMode == .normal,
                        intent: SetN60ModeIntent(preset: .normal)
                    )
                    modeButton(
                        title: "对话",
                        symbol: "cup.and.saucer.fill",
                        active: context.state.isConversationMode,
                        intent: ToggleConversationModeIntent()
                    )
                }
            }
            .padding(14)
            .activityBackgroundTint(Color.black.opacity(0.82))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 5) {
                        Image(systemName: context.state.mode.mainMode.symbolName)
                            .foregroundStyle(accentColor(for: context.state))
                        Text(context.state.isConversationMode ? "对话" : context.state.mode.mainMode.title)
                            .font(.caption.weight(.bold))
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    HStack(spacing: 6) {
                        Text("L \(context.state.leftBattery.map { "\($0)%" } ?? "--")")
                        Text("R \(context.state.rightBattery.map { "\($0)%" } ?? "--")")
                    }
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 8) {
                        modeButton(
                            title: "降噪",
                            symbol: "ear.badge.waveform",
                            active: !context.state.isConversationMode && context.state.mode.mainMode == .anc,
                            intent: SetN60ModeIntent(preset: .ancAdaptive)
                        )
                        modeButton(
                            title: "通透",
                            symbol: "waveform.and.person.filled",
                            active: !context.state.isConversationMode && context.state.mode.mainMode == .transparency,
                            intent: SetN60ModeIntent(preset: .transparency)
                        )
                        modeButton(
                            title: "正常",
                            symbol: "airpodspro",
                            active: !context.state.isConversationMode && context.state.mode.mainMode == .normal,
                            intent: SetN60ModeIntent(preset: .normal)
                        )
                        modeButton(
                            title: "对话",
                            symbol: "cup.and.saucer.fill",
                            active: context.state.isConversationMode,
                            intent: ToggleConversationModeIntent()
                        )
                    }
                    .padding(.top, 4)
                }
            } compactLeading: {
                Image(systemName: context.state.isConversationMode ? "cup.and.saucer.fill" : context.state.mode.mainMode.symbolName)
                    .foregroundStyle(accentColor(for: context.state))
            } compactTrailing: {
                Text(context.state.lowestBud.map { "\($0)%" } ?? "--")
                    .font(.caption2.weight(.bold).monospacedDigit())
                    .foregroundStyle((context.state.lowestBud ?? 100) <= 20 ? .red : .green)
            } minimal: {
                Image(systemName: context.state.mode.mainMode.symbolName)
                    .foregroundStyle(accentColor(for: context.state))
            }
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

    private func batteryPill(label: String, value: Int?) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(value.map { "\($0)%" } ?? "--")
                .font(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle((value ?? 100) <= 20 ? .red : .white)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 5)
        .background(Color.white.opacity(0.1))
        .clipShape(Capsule())
    }

    private func modeButton<I: AppIntent>(title: String, symbol: String, active: Bool, intent: I) -> some View {
        Button(intent: intent) {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.caption.weight(.semibold))
                Text(title)
                    .font(.system(size: 10, weight: .semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(active ? Color.accentColor : Color.white.opacity(0.12))
            .foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
