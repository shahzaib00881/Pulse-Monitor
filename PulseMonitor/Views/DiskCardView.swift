import SwiftUI

struct DiskCardView: View {
    let metrics: DiskMetrics

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(metrics.name)
                    .font(.headline)
                    .foregroundStyle(PulseTheme.primaryText)
                    .lineLimit(1)
                Spacer()
                Text(metrics.mountPath)
                    .font(.caption2)
                    .foregroundStyle(PulseTheme.secondaryText)
                    .lineLimit(1)
            }

            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.08))

                    Capsule()
                        .fill(PulseTheme.diskOrange)
                        .frame(width: geometry.size.width * CGFloat(max(0, min(metrics.usedPercent / 100, 1))))
                        .animation(.easeInOut(duration: 0.4), value: metrics.usedPercent)
                }
            }
            .frame(height: 10)

            HStack {
                Text("Used")
                    .font(.caption)
                    .foregroundStyle(PulseTheme.secondaryText)
                Spacer()
                Text(String(format: "%.0f%%", metrics.usedPercent))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(PulseTheme.primaryText)
            }

            statRow("Capacity", "\(metrics.usedBytes.byteString()) / \(metrics.totalBytes.byteString())")
            statRow("Read", metrics.readBytesPerSecond.byteRateString())
            statRow("Write", metrics.writeBytesPerSecond.byteRateString())
            statRow("Temp", metrics.temperatureC > 0 ? metrics.temperatureC.celsiusString() : "-")
            statRow("Health", metrics.health)
        }
        .frame(maxWidth: .infinity, minHeight: 230, alignment: .topLeading)
        .modifier(PulseCard())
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
