import SwiftUI

struct SystemInfoCardView: View {
    let metrics: SystemInfoMetrics

    @State private var clockNow = Date()
    private let clockTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("System Info")
                .font(.headline)
                .foregroundStyle(PulseTheme.primaryText)

            statRow("macOS", metrics.macOSVersion)
            statRow("Model", metrics.modelName)
            statRow("Identifier", metrics.modelIdentifier)
            statRow("CPU", metrics.cpuName)
            statRow("Uptime", uptimeString(from: metrics.uptimeSeconds))
            statRow("Last Updated", liveClockString(from: clockNow))

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 230, alignment: .topLeading)
        .modifier(PulseCard())
        .onReceive(clockTimer) { date in
            clockNow = date
        }
    }

    private func statRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(label)
                .font(.caption)
                .foregroundStyle(PulseTheme.secondaryText)
                .frame(width: 78, alignment: .leading)

            Text(value)
                .font(.caption.weight(.semibold))
                .foregroundStyle(PulseTheme.primaryText)
                .lineLimit(2)

            Spacer(minLength: 0)
        }
    }

    private func uptimeString(from uptime: TimeInterval) -> String {
        let total = Int(uptime)
        let days = total / 86_400
        let hours = (total % 86_400) / 3_600
        let minutes = (total % 3_600) / 60
        return "\(days)d \(hours)h \(minutes)m"
    }

    private func liveClockString(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "hh:mm:ss a"
        return formatter.string(from: date)
    }
}
