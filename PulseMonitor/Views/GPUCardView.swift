import SwiftUI

struct GPUCardView: View {
    let metrics: GPUMetrics

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("GPU")
                    .font(.headline)
                    .foregroundStyle(PulseTheme.primaryText)
                Spacer()
                Text(metrics.devices.count > 1 ? "iGPU + dGPU" : "Single GPU")
                    .font(.caption)
                    .foregroundStyle(PulseTheme.secondaryText)
            }

            ArcGauge(
                value: metrics.overallUsagePercent,
                accent: PulseTheme.gpuGreen,
                valueString: String(format: "%.0f%%", metrics.overallUsagePercent),
                subtitle: "Utilization"
            )
            .frame(height: 180)

            ForEach(metrics.devices) { device in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(device.name)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(PulseTheme.primaryText)
                            .lineLimit(1)
                        Spacer()
                        Text(device.isIntegrated ? "Integrated" : "Discrete")
                            .font(.caption2)
                            .foregroundStyle(PulseTheme.secondaryText)
                    }

                    HStack(spacing: 12) {
                        Text(String(format: "%.0f%%", device.utilizationPercent))
                        Text(device.temperatureC > 0 ? device.temperatureC.celsiusString() : "-")
                        Text(vramString(device))
                    }
                    .font(.caption)
                    .foregroundStyle(PulseTheme.secondaryText)
                }
            }

            SparklineView(values: metrics.sparkline, accent: PulseTheme.gpuGreen, maxValue: 100)
        }
        .frame(maxWidth: .infinity, minHeight: 300, alignment: .topLeading)
        .modifier(PulseCard())
    }

    private func vramString(_ device: GPUDeviceMetrics) -> String {
        guard device.vramTotalBytes > 0 else {
            return String(format: "%.2f GB", Double(device.vramUsedBytes) / 1_000_000_000.0)
        }
        return String(
            format: "%.2f / %.2f GB",
            Double(device.vramUsedBytes) / 1_000_000_000.0,
            Double(device.vramTotalBytes) / 1_000_000_000.0
        )
    }
}
