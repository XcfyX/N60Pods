import SwiftUI
import MapKit

struct FinderView: View {
    @EnvironmentObject var ble: N60BLEManager
    @EnvironmentObject var smart: N60SmartFeatures

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    rssiRadarCard
                    lastLocationCard
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("查找耳机")
            .onAppear {
                if ble.connectionState == .connected {
                    ble.startRSSIPolling()
                }
            }
            .onDisappear {
                ble.stopRSSIPolling()
            }
        }
    }

    private var rssiRadarCard: some View {
        let rssi = ble.currentRSSI
        let strength = normalizedStrength(rssi: rssi)

        return VStack(spacing: 16) {
            HStack {
                Text("室内蓝牙雷达")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(ble.connectionState == .connected ? "实时测距中" : "需蓝牙在范围内")
                    .font(.caption)
                    .foregroundStyle(ble.connectionState == .connected ? .green : .secondary)
            }

            ZStack {
                ForEach(0..<4, id: \.self) { idx in
                    Circle()
                        .stroke(radarColor(strength: strength).opacity(0.22), lineWidth: 1.5)
                        .frame(width: CGFloat(64 + idx * 42), height: CGFloat(64 + idx * 42))
                }

                Circle()
                    .fill(radarColor(strength: strength).opacity(0.18))
                    .frame(width: CGFloat(60 + strength * 130), height: CGFloat(60 + strength * 130))
                    .animation(.easeInOut(duration: 0.5), value: strength)

                VStack(spacing: 4) {
                    Image(systemName: "airpodspro")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(radarColor(strength: strength))
                    Text(rssi.map { "\($0) dBm" } ?? "-- dBm")
                        .font(.headline.monospacedDigit())
                    Text(proximityLabel(rssi: rssi))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(radarColor(strength: strength))
                }
            }
            .frame(height: 205)

            Text("走动时观察信号强度：数值越接近 0（如 -45 dBm）代表耳机越近。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(18)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var lastLocationCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("最后断开位置")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if let date = smart.lastDisconnectedAt {
                    Text(date.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if let coord = smart.lastDisconnectedCoordinate {
                Map(initialPosition: .region(MKCoordinateRegion(
                    center: coord,
                    span: MKCoordinateSpan(latitudeDelta: 0.005, longitudeDelta: 0.005)
                ))) {
                    Marker("QCY N60", systemImage: "airpodspro", coordinate: coord)
                        .tint(.blue)
                }
                .frame(height: 210)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                HStack(spacing: 10) {
                    Button {
                        let item = MKMapItem(placemark: MKPlacemark(coordinate: coord))
                        item.name = "QCY MeloBuds N60"
                        item.openInMaps(launchOptions: [
                            MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking
                        ])
                    } label: {
                        Label("在苹果地图导航", systemImage: "map.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(Color.accentColor)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }

                    Button {
                        smart.saveCurrentLocationNow()
                    } label: {
                        Image(systemName: "location.fill")
                            .font(.subheadline.weight(.semibold))
                            .padding(11)
                            .background(Color(.tertiarySystemGroupedBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "mappin.slash.circle")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("尚未记录位置。授予「使用期间定位」权限后，每次耳机断开都会自动在地图上打点。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("授予位置权限并立即标记") {
                        smart.saveCurrentLocationNow()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            }
        }
        .padding(18)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func normalizedStrength(rssi: Int?) -> Double {
        guard let rssi = rssi else { return 0.1 }
        // -40 dBm -> 1.0 (very close), -95 dBm -> 0.05 (far)
        let clamped = Double(max(-95, min(-40, rssi)))
        return (clamped + 95.0) / 55.0
    }

    private func radarColor(strength: Double) -> Color {
        if strength > 0.72 { return .green }
        if strength > 0.42 { return .blue }
        return .orange
    }

    private func proximityLabel(rssi: Int?) -> String {
        guard let rssi = rssi else { return "等待信号" }
        if rssi >= -52 { return "就在手边（< 1 米）" }
        if rssi >= -66 { return "很近（1~3 米）" }
        if rssi >= -78 { return "附近（3~7 米）" }
        return "较远（> 7 米）"
    }
}
