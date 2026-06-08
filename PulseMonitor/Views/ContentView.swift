import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: SystemDataStore

    private let topColumns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
    private let tripleColumns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        ZStack(alignment: .bottom) {
            VisualEffectBackground()
                .ignoresSafeArea()

            PulseTheme.windowBackground
                .ignoresSafeArea()

            VStack(spacing: 0) {
                titleBar

                ScrollView {
                    VStack(spacing: 12) {
                        LazyVGrid(columns: topColumns, spacing: 12) {
                            CPUCardView(metrics: store.cpuMetrics)
                            GPUCardView(metrics: store.gpuMetrics)
                        }

                        LazyVGrid(columns: tripleColumns, spacing: 12) {
                            RAMCardView(metrics: store.ramMetrics)

                            ForEach(Array(store.diskMetrics.prefix(2))) { disk in
                                DiskCardView(metrics: disk)
                            }

                            if store.diskMetrics.count < 2 {
                                ForEach(0 ..< (2 - store.diskMetrics.count), id: \.self) { _ in
                                    EmptyDiskCardView()
                                }
                            }
                        }

                        LazyVGrid(columns: topColumns, spacing: 12) {
                            NetworkCardView(metrics: store.networkMetrics)
                            BatteryCardView(metrics: store.batteryMetrics)
                        }

                        LazyVGrid(columns: topColumns, spacing: 12) {
                            FanCardView(fans: store.fanMetrics)
                            SystemInfoCardView(metrics: store.systemInfoMetrics)
                        }

                        SmartStatusCardView(metrics: store.smartStatus)
                            .frame(maxWidth: .infinity)
                    }
                    .padding(16)
                    .padding(.bottom, 56)
                }
            }

            StatusBarView()
                .environmentObject(store)
                .frame(height: 44)
        }
        .frame(minWidth: 920, minHeight: 780)
    }

    private var titleBar: some View {
        HStack(spacing: 10) {
            Text("⚡ PulseMonitor")
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(PulseTheme.primaryText)

            Spacer()

            Button {
                store.manualRefresh()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 14, weight: .semibold))
            }
            .buttonStyle(TitleIconButtonStyle())

            Button {
                NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 14, weight: .semibold))
            }
            .buttonStyle(TitleIconButtonStyle())
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
        .background(Color.black.opacity(0.18))
    }
}

struct TitleIconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(PulseTheme.secondaryText)
            .padding(8)
            .background(
                Circle()
                    .fill(Color.white.opacity(configuration.isPressed ? 0.18 : 0.1))
            )
            .scaleEffect(configuration.isPressed ? 0.95 : 1.0)
    }
}

struct EmptyDiskCardView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Disk")
                .font(.headline)
                .foregroundStyle(PulseTheme.primaryText)
            Text("No additional internal volume")
                .font(.subheadline)
                .foregroundStyle(PulseTheme.secondaryText)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 230, alignment: .topLeading)
        .modifier(PulseCard())
    }
}

struct PulseTheme {
    static let intelBlue = Color(hex: "#0071C5")
    static let gpuGreen = Color(hex: "#56C271")
    static let ramPurple = Color(hex: "#B57BFF")
    static let diskOrange = Color(hex: "#FF9500")
    static let networkCyan = Color(hex: "#00B4D8")
    static let batteryYellow = Color(hex: "#FFD60A")
    static let fanSky = Color(hex: "#38BDF8")

    static let cardBackground = Color(hex: "#111318").opacity(0.85)
    static let cardBorder = Color.white.opacity(0.08)
    static let windowBackground = Color(hex: "#0B0D12")
    static let primaryText = Color(hex: "#F0F2F8")
    static let secondaryText = Color(hex: "#636878")
}

struct PulseCard: ViewModifier {
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(PulseTheme.cardBackground)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Color.white.opacity(hovering ? 0.18 : 0.08), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.35), radius: 16, y: 6)
            )
            .scaleEffect(hovering ? 1.015 : 1.0)
            .animation(.easeOut(duration: 0.15), value: hovering)
            .onHover { value in
                hovering = value
            }
    }
}

struct ArcGauge: View {
    let value: Double
    let accent: Color
    let valueString: String
    let subtitle: String

    var body: some View {
        ZStack {
            GaugeArc(progress: 1)
                .stroke(Color.white.opacity(0.08), style: StrokeStyle(lineWidth: 12, lineCap: .round))

            GaugeArc(progress: value / 100)
                .stroke(accent, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                .animation(.spring(response: 0.6, dampingFraction: 0.8), value: value)

            GaugeArc(progress: value / 100)
                .stroke(accent.opacity(0.15), style: StrokeStyle(lineWidth: 20, lineCap: .round))
                .blur(radius: 4)
                .animation(.spring(response: 0.6, dampingFraction: 0.8), value: value)

            VStack(spacing: 2) {
                AnimatingNumberText(value: value, format: "%.0f%%")
                    .font(.system(size: 38, weight: .bold, design: .rounded))
                    .foregroundStyle(PulseTheme.primaryText)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(PulseTheme.secondaryText)
            }
        }
    }
}

struct GaugeArc: Shape {
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let clamped = max(0, min(progress, 1))

        let start = Angle(degrees: 135)
        let totalSweep = 270.0 * clamped
        let end = Angle(degrees: 135 - totalSweep)

        path.addArc(
            center: CGPoint(x: rect.midX, y: rect.midY),
            radius: min(rect.width, rect.height) * 0.42,
            startAngle: start,
            endAngle: end,
            clockwise: true
        )

        return path
    }
}

struct SparklineView: View {
    let values: [Double]
    let accent: Color
    let maxValue: Double

    var body: some View {
        Canvas { context, size in
            drawGrid(context: &context, size: size)
            drawArea(context: &context, size: size)
            drawLine(context: &context, size: size)
        }
        .frame(height: 80)

        Text("60s -> 0s")
            .font(.caption2)
            .foregroundStyle(PulseTheme.secondaryText)
    }

    private func drawGrid(context: inout GraphicsContext, size: CGSize) {
        for step in 1 ... 4 {
            let y = size.height * CGFloat(step) / 4.0
            var path = Path()
            path.move(to: CGPoint(x: 0, y: y))
            path.addLine(to: CGPoint(x: size.width, y: y))
            context.stroke(path, with: .color(Color.white.opacity(0.05)), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
        }
    }

    private func drawArea(context: inout GraphicsContext, size: CGSize) {
        let points = normalizedPoints(in: size)
        guard points.count > 1 else { return }

        var area = Path()
        area.move(to: CGPoint(x: 0, y: size.height))
        for point in points {
            area.addLine(to: point)
        }
        area.addLine(to: CGPoint(x: size.width, y: size.height))
        area.closeSubpath()

        let gradient = Gradient(colors: [accent.opacity(0.3), .clear])
        context.fill(area, with: .linearGradient(gradient, startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: size.height)))
    }

    private func drawLine(context: inout GraphicsContext, size: CGSize) {
        let points = normalizedPoints(in: size)
        guard points.count > 1 else { return }

        var line = Path()
        line.move(to: points[0])
        for point in points.dropFirst() {
            line.addLine(to: point)
        }

        context.stroke(line, with: .color(accent), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
    }

    private func normalizedPoints(in size: CGSize) -> [CGPoint] {
        guard !values.isEmpty else {
            return []
        }

        let span = max(maxValue, 1)

        return values.enumerated().map { index, value in
            let x = size.width * CGFloat(index) / CGFloat(max(values.count - 1, 1))
            let clamped = max(0, min(value, span))
            let y = size.height - (size.height * CGFloat(clamped / span))
            return CGPoint(x: x, y: y)
        }
    }
}

struct AnimatingNumberText: View, Animatable {
    var value: Double
    let format: String

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Text(String(format: format, value))
            .animation(.easeInOut(duration: 0.4), value: value)
    }
}

struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .fullScreenUI
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = .fullScreenUI
    }
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)

        let r, g, b, a: UInt64
        switch cleaned.count {
        case 8:
            (r, g, b, a) = (int >> 24, (int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (r, g, b, a) = (int >> 16, (int >> 8) & 0xFF, int & 0xFF, 255)
        }

        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}

extension UInt64 {
    func byteString(decimal: Int = 1) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB, .useTB]
        formatter.countStyle = .decimal
        formatter.includesUnit = true
        formatter.includesCount = true

        let text = formatter.string(fromByteCount: Int64(self))
        if decimal <= 0 {
            return text
        }

        return text
            .replacingOccurrences(of: " bytes", with: " B")
            .replacingOccurrences(of: " bytes", with: " B")
    }
}

extension Double {
    func byteRateString() -> String {
        if self >= 1_000_000 {
            return String(format: "%.2f MB/s", self / 1_000_000.0)
        }
        if self >= 1_000 {
            return String(format: "%.0f KB/s", self / 1_000.0)
        }
        return String(format: "%.0f B/s", self)
    }

    func celsiusString() -> String {
        String(format: "%.1f°C", self)
    }
}
