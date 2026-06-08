import SwiftUI

@main
struct PulseMonitorApp: App {
    @StateObject private var store = SystemDataStore()

    var body: some Scene {
        WindowGroup("PulseMonitor") {
            ContentView()
                .environmentObject(store)
                .frame(minWidth: 920, minHeight: 780)
        }
        .windowStyle(.hiddenTitleBar)

        if #available(macOS 13.0, *) {
            MenuBarExtra(store.menuBarSummary, systemImage: "waveform.path.ecg") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("CPU: \(Int(store.cpuMetrics.overallUsagePercent.rounded()))% at \(String(format: "%.1f", store.cpuMetrics.temperatureC))°C")
                        .font(.caption)
                    Text("GPU: \(Int(store.gpuMetrics.overallUsagePercent.rounded()))% at \(String(format: "%.1f", store.gpuMetrics.overallTemperatureC))°C")
                        .font(.caption)
                    Text("RAM: \(Int(store.ramMetrics.usedPercent.rounded()))%")
                        .font(.caption)
                    Divider()
                    Button("Open PulseMonitor") {
                        openMainWindow()
                    }
                    Button("Quit") {
                        NSApp.terminate(nil)
                    }
                }
                .padding(10)
                .frame(width: 220)
            }
            .menuBarExtraStyle(.window)
        }
    }

    private func openMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        for window in NSApp.windows {
            window.makeKeyAndOrderFront(nil)
        }
    }
}
