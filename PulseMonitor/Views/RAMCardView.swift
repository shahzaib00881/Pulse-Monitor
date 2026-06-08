import SwiftUI

struct RAMCardView: View {
    let metrics: RAMMetrics

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("RAM")
                    .font(.headline)
                    .foregroundStyle(PulseTheme.primaryText)
                Spacer()
                Text("\(metrics.totalBytes.byteString())")
                    .font(.caption)
                    .foregroundStyle(PulseTheme.secondaryText)
            }

            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.08))
                    Capsule()
                        .fill(PulseTheme.ramPurple)
                        .frame(width: geometry.size.width * CGFloat(max(0, min(metrics.usedPercent / 100.0, 1.0))))
                        .animation(.easeInOut(duration: 0.4), value: metrics.usedPercent)
                }
            }
            .frame(height: 12)

            HStack {
                Text("Used")
                    .font(.caption)
                    .foregroundStyle(PulseTheme.secondaryText)
                Spacer()
                AnimatingNumberText(value: metrics.usedPercent, format: "%.0f%%")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(PulseTheme.primaryText)
            }

            statRow("Committed", metrics.committedBytes.byteString())
            statRow("Speed", metrics.speedLabel)
            statRow("Slots", metrics.slotsLabel)

            SparklineView(values: metrics.sparkline, accent: PulseTheme.ramPurple, maxValue: 100)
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
        }
    }
}
