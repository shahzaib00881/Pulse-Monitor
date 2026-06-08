import SwiftUI

struct NetworkCardView: View {
    let metrics: NetworkMetrics

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Network")
                    .font(.headline)
                    .foregroundStyle(PulseTheme.primaryText)
                Spacer()
                Text(metrics.interfaceName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(PulseTheme.secondaryText)
            }

            statRow("IP", metrics.ipAddress)
            statRow("Download", metrics.downloadBytesPerSecond.byteRateString())
            statRow("Upload", metrics.uploadBytesPerSecond.byteRateString())

            if metrics.interfaceName == "en1" {
                statRow("Link", "Ethernet")
            } else {
                statRow("SSID", metrics.ssid ?? "-")
                statRow("Signal", signalString)
                if let tx = metrics.transmitRateMbps {
                    statRow("Link Rate", String(format: "%.0f Mbps", tx))
                }
            }

            if let latency = metrics.latencyMs {
                statRow("Latency", String(format: "%.1f ms", latency))
            } else {
                statRow("Latency", "-")
            }

            SparklineView(
                values: metrics.sparklineDownload,
                accent: PulseTheme.networkCyan,
                maxValue: max(metrics.sparklineDownload.max() ?? 1, 1)
            )
        }
        .frame(maxWidth: .infinity, minHeight: 230, alignment: .topLeading)
        .modifier(PulseCard())
    }

    private var signalString: String {
        guard let signal = metrics.signalQuality else {
            return "-"
        }
        if let rssi = metrics.rssi {
            return "\(signal) (\(rssi) dBm)"
        }
        return signal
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
