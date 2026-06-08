import SwiftUI

struct CPUCardView: View {
    let metrics: CPUMetrics

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("CPU")
                    .font(.headline)
                    .foregroundStyle(PulseTheme.primaryText)
                Spacer()
                Text(metrics.brandString)
                    .font(.caption)
                    .foregroundStyle(PulseTheme.secondaryText)
                    .lineLimit(1)
            }

            ArcGauge(
                value: metrics.overallUsagePercent,
                accent: PulseTheme.intelBlue,
                valueString: String(format: "%.0f%%", metrics.overallUsagePercent),
                subtitle: "Utilization"
            )
            .frame(height: 180)

            statRow("Temperature", metrics.temperatureC > 0 ? metrics.temperatureC.celsiusString() : "-")
            statRow("Current Clock", metrics.currentFrequencyGHz > 0 ? String(format: "%.2f GHz", metrics.currentFrequencyGHz) : "-")
            statRow("Base Clock", metrics.baseClockLabel)
            statRow("Threads / Cores", "\(metrics.logicalCoreCount)T / \(metrics.physicalCoreCount)C")

            SparklineView(values: metrics.sparkline, accent: PulseTheme.intelBlue, maxValue: 100)
        }
        .frame(maxWidth: .infinity, minHeight: 300, alignment: .topLeading)
        .modifier(PulseCard())
    }

    private func statRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.caption)
                .foregroundStyle(PulseTheme.secondaryText)
            Spacer()
            Text(value)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(PulseTheme.primaryText)
        }
    }
}
