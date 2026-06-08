import SwiftUI

struct FanCardView: View {
    let fans: [FanMetrics]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Fan Speed")
                    .font(.headline)
                    .foregroundStyle(PulseTheme.primaryText)
                Spacer()
                Text("\(fans.count) fan(s)")
                    .font(.caption)
                    .foregroundStyle(PulseTheme.secondaryText)
            }

            if fans.isEmpty {
                Text("No Intel SMC fan telemetry available")
                    .font(.subheadline)
                    .foregroundStyle(PulseTheme.secondaryText)
                Spacer(minLength: 0)
            } else {
                ForEach(fans) { fan in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(fan.label)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(PulseTheme.primaryText)
                            Spacer()
                            Text(String(format: "%.0f RPM", fan.actualRPM))
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(color(for: fan.percentOfMax))
                        }

                        GeometryReader { geometry in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.08))
                                Capsule()
                                    .fill(color(for: fan.percentOfMax))
                                    .frame(width: geometry.size.width * CGFloat(max(0, min(fan.percentOfMax / 100, 1))))
                                    .animation(.easeInOut(duration: 0.4), value: fan.percentOfMax)
                            }
                        }
                        .frame(height: 8)

                        HStack {
                            Text(String(format: "%.0f - %.0f", fan.minRPM, fan.maxRPM))
                            Spacer()
                            Text(String(format: "Target %.0f", fan.targetRPM))
                        }
                        .font(.caption2)
                        .foregroundStyle(PulseTheme.secondaryText)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 230, alignment: .topLeading)
        .modifier(PulseCard())
    }

    private func color(for percent: Double) -> Color {
        if percent > 75 {
            return .red
        }
        if percent >= 50 {
            return .orange
        }
        return .green
    }
}
