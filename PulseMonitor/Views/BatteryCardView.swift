import SwiftUI

struct BatteryCardView: View {
    let metrics: BatteryMetrics

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Battery")
                    .font(.headline)
                    .foregroundStyle(PulseTheme.primaryText)
                Spacer()
                Text(powerStateLabel)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(PulseTheme.secondaryText)
            }

            if !metrics.isPresent {
                Text("No internal battery detected")
                    .font(.subheadline)
                    .foregroundStyle(PulseTheme.secondaryText)
                Spacer(minLength: 0)
            } else {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.white.opacity(0.08))
                        Capsule()
                            .fill(PulseTheme.batteryYellow)
                            .frame(width: geometry.size.width * CGFloat(max(0, min(Double(metrics.currentCapacityPercent) / 100.0, 1.0))))
                            .animation(.easeInOut(duration: 0.4), value: metrics.currentCapacityPercent)
                    }
                }
                .frame(height: 12)

                statRow("Charge", "\(metrics.currentCapacityPercent)%")
                statRow("Power", String(format: "%.1f W", metrics.powerWatts))
                statRow("Voltage", String(format: "%.2f V", metrics.voltageV))
                statRow("Current", String(format: "%.2f A", metrics.amperageA))
                statRow("Temperature", metrics.temperatureC.celsiusString())
                statRow("Cycles", "\(metrics.cycleCount)")
                statRow("Plan", metrics.powerPlan)
                statRow("Time", timeRemainingLabel)
                statRow("Health", String(format: "%.0f%%", max(0, 100 - metrics.wearPercent)))
            }
        }
        .frame(maxWidth: .infinity, minHeight: 230, alignment: .topLeading)
        .modifier(PulseCard())
    }

    private var powerStateLabel: String {
        guard metrics.isPresent else {
            return "Desktop"
        }
        if metrics.fullyCharged {
            return "Fully Charged"
        }
        if metrics.isCharging {
            return "Charging"
        }
        return metrics.externalConnected ? "AC Connected" : "On Battery"
    }

    private var timeRemainingLabel: String {
        guard let minutes = metrics.timeRemainingMinutes, minutes >= 0 else {
            return "-"
        }

        let hours = minutes / 60
        let mins = minutes % 60
        return "\(hours)h \(mins)m"
    }

    private func statRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.caption)
                .foregroundStyle(PulseTheme.secondaryText)
            Spacer()
            Text(value)
                .font(.caption.weight(.semibold))
                .foregroundStyle(PulseTheme.primaryText)
                .lineLimit(1)
        }
    }
}
