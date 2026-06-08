import SwiftUI

struct SmartStatusCardView: View {
    let metrics: SmartStatusMetrics

    var body: some View {
        HStack(spacing: 22) {
            pillar(
                label: "Overall Health",
                value: metrics.overallHealth,
                isGood: metrics.overallHealth == "Good"
            )

            pillar(
                label: "Reallocated",
                value: metrics.hasReallocatedData ? "\(metrics.reallocatedSectors)" : "N/A",
                isGood: metrics.hasReallocatedData ? metrics.reallocatedSectors == 0 : true
            )

            pillar(
                label: "Power-On Hours",
                value: metrics.hasPowerOnHoursData ? "\(metrics.powerOnHours)h" : "N/A",
                isGood: true
            )

            let tempValue = metrics.hasTemperatureData ? String(format: "%.0f°C", metrics.temperatureC) : "N/A"
            pillar(
                label: "Temperature",
                value: tempValue,
                isGood: metrics.hasTemperatureData ? metrics.temperatureC <= 55 : true,
                caution: metrics.hasTemperatureData ? (metrics.temperatureC > 55 && metrics.temperatureC <= 65) : false,
                critical: metrics.hasTemperatureData ? (metrics.temperatureC > 65) : false
            )

            pillar(
                label: "Drive Status",
                value: metrics.driveStatus,
                isGood: metrics.driveStatus == "OK"
            )
        }
        .frame(maxWidth: .infinity)
        .modifier(PulseCard())
    }

    private func pillar(
        label: String,
        value: String,
        isGood: Bool,
        caution: Bool = false,
        critical: Bool = false
    ) -> some View {
        VStack(spacing: 6) {
            Image(systemName: isGood ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.title2)
                .foregroundStyle(statusColor(isGood: isGood, caution: caution, critical: critical))

            Text(label)
                .font(.caption)
                .foregroundStyle(PulseTheme.secondaryText)

            Text(value)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(PulseTheme.primaryText)
        }
        .frame(maxWidth: .infinity)
    }

    private func statusColor(isGood: Bool, caution: Bool, critical: Bool) -> Color {
        if critical {
            return .red
        }
        if caution {
            return .orange
        }
        return isGood ? .green : .orange
    }
}
