import Combine
import Foundation
import Darwin

@MainActor
final class SystemDataStore: ObservableObject {
    enum HealthLevel {
        case healthy
        case warning
        case critical
    }

    @Published var cpuMetrics = CPUMetrics()
    @Published var gpuMetrics = GPUMetrics()
    @Published var ramMetrics = RAMMetrics()
    @Published var diskMetrics: [DiskMetrics] = []
    @Published var networkMetrics = NetworkMetrics()
    @Published var batteryMetrics = BatteryMetrics()
    @Published var fanMetrics: [FanMetrics] = []
    @Published var systemInfoMetrics = SystemInfoMetrics()
    @Published var smartStatus = SmartStatusMetrics()

    private let smcReader: SMCReader?
    private let cpuMonitor: CPUMonitor
    private let gpuMonitor: GPUMonitor
    private let ramMonitor: RAMMonitor
    private let diskMonitor: DiskMonitor
    private let networkMonitor: NetworkMonitor
    private let batteryMonitor: BatteryMonitor
    private let fanMonitor: FanMonitor

    private var updateCancellable: AnyCancellable?

    init() {
        self.smcReader = SMCReader()
        self.cpuMonitor = CPUMonitor(smcReader: smcReader)
        self.gpuMonitor = GPUMonitor(smcReader: smcReader)
        self.ramMonitor = RAMMonitor()
        self.diskMonitor = DiskMonitor(smcReader: smcReader)
        self.networkMonitor = NetworkMonitor()
        self.batteryMonitor = BatteryMonitor()
        self.fanMonitor = FanMonitor(smcReader: smcReader)

        self.systemInfoMetrics = buildSystemInfo()

        refreshAll()
        startTimer()
    }

    deinit {
        updateCancellable?.cancel()
    }

    var menuBarSummary: String {
        "⚡ \(Int(cpuMetrics.overallUsagePercent.rounded()))%  \(Int(ramMetrics.usedPercent.rounded()))%  \(Int(gpuMetrics.overallUsagePercent.rounded()))%"
    }

    var totalBytesRead: UInt64 {
        diskMetrics.map(\.totalBytesRead).max() ?? 0
    }

    var totalBytesWritten: UInt64 {
        diskMetrics.map(\.totalBytesWritten).max() ?? 0
    }

    var healthLevel: HealthLevel {
        if cpuMetrics.temperatureC > 95
            || gpuMetrics.overallTemperatureC > 90
            || (smartStatus.hasTemperatureData && smartStatus.temperatureC > 70)
        {
            return .critical
        }

        if cpuMetrics.temperatureC > 85
            || gpuMetrics.overallTemperatureC > 80
            || (smartStatus.hasTemperatureData && smartStatus.temperatureC > 55)
        {
            return .warning
        }

        if smartStatus.overallHealth == "Warning" {
            return .warning
        }

        return .healthy
    }

    var healthMessage: String {
        if cpuMetrics.temperatureC > 95 {
            return "Critical: CPU Temp High"
        }
        if gpuMetrics.overallTemperatureC > 90 {
            return "Critical: GPU Temp High"
        }
        if smartStatus.hasTemperatureData, smartStatus.temperatureC > 70 {
            return "Critical: Drive Temp High"
        }
        if cpuMetrics.temperatureC > 85 {
            return "Warning: High CPU Temp"
        }
        if gpuMetrics.overallTemperatureC > 80 {
            return "Warning: High GPU Temp"
        }
        if smartStatus.overallHealth == "Warning" {
            return "Warning: Drive Health"
        }
        return "System Healthy"
    }

    func manualRefresh() {
        refreshAll()
    }

    private func startTimer() {
        updateCancellable = Timer
            .publish(every: 1.5, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                self?.refreshAll()
            }
    }

    private func refreshAll() {
        cpuMetrics = cpuMonitor.update()
        gpuMetrics = gpuMonitor.update()
        ramMetrics = ramMonitor.update()

        let diskResult = diskMonitor.update()
        diskMetrics = diskResult.disks
        smartStatus = diskResult.smartStatus

        networkMetrics = networkMonitor.update()
        batteryMetrics = batteryMonitor.update()
        fanMetrics = fanMonitor.update()

        systemInfoMetrics = buildSystemInfo()
    }

    private func buildSystemInfo() -> SystemInfoMetrics {
        let modelIdentifier = Self.sysctlString("hw.model") ?? "Unknown"
        let rawCPUName = Self.sysctlString("machdep.cpu.brand_string") ?? "Intel CPU"

        return SystemInfoMetrics(
            macOSVersion: ProcessInfo.processInfo.operatingSystemVersionString,
            modelIdentifier: modelIdentifier,
            modelName: Self.modelNameLookup[modelIdentifier] ?? modelIdentifier,
            cpuName: cleanCPUName(rawCPUName),
            uptimeSeconds: ProcessInfo.processInfo.systemUptime,
            lastUpdated: Date()
        )
    }

    private func cleanCPUName(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "Intel(R) Core(TM) ", with: "")
            .replacingOccurrences(of: " CPU", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func sysctlString(_ name: String) -> String? {
        var size: size_t = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else {
            return nil
        }

        var buffer = [CChar](repeating: 0, count: Int(size))
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else {
            return nil
        }

        return String(cString: buffer)
    }

    private static let modelNameLookup: [String: String] = [
        "MacBookPro15,1": "MacBook Pro (2018, 15-inch)",
        "MacBookPro15,2": "MacBook Pro (2018, 13-inch)",
        "MacBookPro15,3": "MacBook Pro (2019, 15-inch)",
        "MacBookPro15,4": "MacBook Pro (2019, 13-inch)",
        "MacBookPro16,1": "MacBook Pro (2019, 16-inch)",
        "MacBookPro16,2": "MacBook Pro (2020, 13-inch)",
        "MacBookPro16,3": "MacBook Pro (2020, 13-inch, 2 ports)",
        "MacBookPro16,4": "MacBook Pro (2019, 16-inch, Radeon)",
        "MacBookPro17,1": "MacBook Pro (2020, 13-inch)",
        "MacBookAir8,1": "MacBook Air (2018)",
        "MacBookAir8,2": "MacBook Air (2019)",
        "MacBookAir9,1": "MacBook Air (2020 Intel)",
        "MacBookAir10,1": "MacBook Air (2020)",
        "Macmini8,1": "Mac mini (2018)",
        "iMac18,1": "iMac (2017, 21.5-inch)",
        "iMac18,2": "iMac (2017, 21.5-inch Retina)",
        "iMac18,3": "iMac (2017, 27-inch Retina)",
        "iMac19,1": "iMac (2019, 27-inch)",
        "iMac19,2": "iMac (2019, 21.5-inch)",
        "iMac20,1": "iMac (2020, 27-inch)",
        "iMac20,2": "iMac (2020, 27-inch High-End)",
        "iMacPro1,1": "iMac Pro (2017)",
        "MacPro6,1": "Mac Pro (2013)",
        "MacPro7,1": "Mac Pro (2019)",
        "MacBook10,1": "MacBook (2017)",
        "MacBook9,1": "MacBook (2016)",
        "MacBook8,1": "MacBook (2015)"
    ]
}
