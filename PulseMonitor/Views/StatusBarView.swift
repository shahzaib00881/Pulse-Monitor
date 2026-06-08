import SwiftUI

struct StatusBarView: View {
    @EnvironmentObject private var store: SystemDataStore

    @State private var pulse = false
    @State private var currentBeat = 0

    private let beatTimer = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()
    private let beatColors: [Color] = [
        PulseTheme.intelBlue,
        PulseTheme.gpuGreen,
        PulseTheme.ramPurple,
        PulseTheme.diskOrange,
        PulseTheme.networkCyan,
        PulseTheme.batteryYellow
    ]

    var body: some View {
        ZStack {
            Color(hex: "#090B0F")

            VStack(spacing: 0) {
                Rectangle()
                    .fill(Color.white.opacity(0.06))
                    .frame(height: 1)
                Spacer()
            }

            HStack(spacing: 16) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 8, height: 8)
                        .scaleEffect(pulse ? 1.1 : 0.8)
                        .animation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true), value: pulse)

                    Text(store.healthMessage)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(PulseTheme.primaryText)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 24) {
                    chip("⏱ Uptime", uptimeText)
                    chip("📥 Read", store.totalBytesRead.byteString())
                    chip("📤 Written", store.totalBytesWritten.byteString())
                }
                .frame(maxWidth: .infinity, alignment: .center)

                HStack(spacing: 3) {
                    ForEach(0 ..< 6, id: \.self) { index in
                        Circle()
                            .fill(beatColors[index % beatColors.count])
                            .frame(width: 5, height: 5)
                            .scaleEffect(currentBeat == index ? 1.5 : 0.8)
                            .animation(.easeInOut(duration: 0.3), value: currentBeat)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.horizontal, 14)
        }
        .frame(height: 44)
        .onAppear {
            pulse = true
        }
        .onReceive(beatTimer) { _ in
            currentBeat = (currentBeat + 1) % 6
        }
    }

    private var statusColor: Color {
        switch store.healthLevel {
        case .healthy:
            return .green
        case .warning:
            return .orange
        case .critical:
            return .red
        }
    }

    private var uptimeText: String {
        let uptime = Int(store.systemInfoMetrics.uptimeSeconds)
        let days = uptime / 86_400
        let hours = (uptime % 86_400) / 3_600
        let minutes = (uptime % 3_600) / 60
        return "\(days)d \(hours)h \(minutes)m"
    }

    private func chip(_ title: String, _ value: String) -> some View {
        Text("\(title): \(value)")
            .font(.caption)
            .foregroundStyle(PulseTheme.secondaryText)
            .lineLimit(1)
    }
}
