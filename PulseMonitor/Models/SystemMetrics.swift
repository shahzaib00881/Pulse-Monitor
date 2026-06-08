import Foundation

struct CPUMetrics {
    var overallUsagePercent: Double = 0
    var perCoreUsagePercent: [Double] = []
    var temperatureC: Double = 0
    var currentFrequencyGHz: Double = 0
    var maxFrequencyGHz: Double = 0
    var baseClockLabel: String = "-"
    var physicalCoreCount: Int = 0
    var logicalCoreCount: Int = 0
    var brandString: String = "Intel CPU"
    var sparkline: [Double] = []
}

struct GPUDeviceMetrics: Identifiable {
    let id: UUID = UUID()
    var name: String
    var isIntegrated: Bool
    var utilizationPercent: Double
    var temperatureC: Double
    var vramUsedBytes: UInt64
    var vramTotalBytes: UInt64
    var coreClockGHz: Double
}

struct GPUMetrics {
    var devices: [GPUDeviceMetrics] = []
    var overallUsagePercent: Double = 0
    var overallTemperatureC: Double = 0
    var sparkline: [Double] = []
}

struct RAMMetrics {
    var totalBytes: UInt64 = 0
    var usedBytes: UInt64 = 0
    var wiredBytes: UInt64 = 0
    var activeBytes: UInt64 = 0
    var inactiveBytes: UInt64 = 0
    var compressedBytes: UInt64 = 0
    var freeBytes: UInt64 = 0
    var committedBytes: UInt64 = 0
    var usedPercent: Double = 0
    var speedLabel: String = "Unknown"
    var slotsLabel: String = "-"
    var sparkline: [Double] = []
}

struct DiskMetrics: Identifiable {
    let id: String
    var name: String
    var mountPath: String
    var totalBytes: UInt64
    var availableBytes: UInt64
    var usedBytes: UInt64
    var usedPercent: Double
    var readBytesPerSecond: Double
    var writeBytesPerSecond: Double
    var totalBytesRead: UInt64
    var totalBytesWritten: UInt64
    var temperatureC: Double
    var reallocatedSectors: Int
    var powerOnHours: Int
    var health: String
}

struct NetworkMetrics {
    var interfaceName: String = "-"
    var ipAddress: String = "-"
    var downloadBytesPerSecond: Double = 0
    var uploadBytesPerSecond: Double = 0
    var ssid: String?
    var rssi: Int?
    var signalQuality: String?
    var transmitRateMbps: Double?
    var latencyMs: Double?
    var sparklineDownload: [Double] = []
    var sparklineUpload: [Double] = []
}

struct BatteryMetrics {
    var isPresent: Bool = false
    var currentCapacityPercent: Int = 0
    var maxCapacityPercent: Int = 100
    var isCharging: Bool = false
    var externalConnected: Bool = false
    var fullyCharged: Bool = false
    var voltageV: Double = 0
    var amperageA: Double = 0
    var instantAmperageA: Double = 0
    var temperatureC: Double = 0
    var cycleCount: Int = 0
    var designCapacitymAh: Int = 0
    var rawMaxCapacitymAh: Int = 0
    var batteryHealthText: String = "Unknown"
    var powerWatts: Double = 0
    var timeRemainingMinutes: Int?
    var wearPercent: Double = 0
    var powerPlan: String = "Balanced"
}

struct FanMetrics: Identifiable {
    let id: Int
    var label: String
    var actualRPM: Double
    var minRPM: Double
    var maxRPM: Double
    var targetRPM: Double
    var safeRPM: Double
    var percentOfMax: Double
}

struct SystemInfoMetrics {
    var macOSVersion: String = ProcessInfo.processInfo.operatingSystemVersionString
    var modelIdentifier: String = "-"
    var modelName: String = "Intel Mac"
    var cpuName: String = "Intel CPU"
    var uptimeSeconds: TimeInterval = 0
    var lastUpdated: Date = Date()
}

struct SmartStatusMetrics {
    var overallHealth: String = "Unknown"
    var reallocatedSectors: Int = 0
    var powerOnHours: Int = 0
    var temperatureC: Double = 0
    var driveStatus: String = "Unknown"
    var hasReallocatedData: Bool = false
    var hasPowerOnHoursData: Bool = false
    var hasTemperatureData: Bool = false
}
