import Foundation
import Darwin

final class CPUMonitor {
    private let smcReader: SMCReader?
    private var previousTicks: [[UInt32]]?
    private var usageHistory = RollingBuffer<Double>(capacity: 60)

    private let logicalCoreCount: Int
    private let physicalCoreCount: Int
    private let maxFrequencyGHz: Double
    private let brandString: String
    private let baseClockLabel: String

    init(smcReader: SMCReader?) {
        self.smcReader = smcReader
        self.logicalCoreCount = CPUMonitor.sysctlInt("hw.logicalcpu")
        self.physicalCoreCount = CPUMonitor.sysctlInt("hw.physicalcpu")

        let maxHz = CPUMonitor.sysctlUInt64("hw.cpufrequency_max")
        self.maxFrequencyGHz = maxHz > 0 ? Double(maxHz) / 1_000_000_000.0 : 0

        let rawBrand = CPUMonitor.sysctlString("machdep.cpu.brand_string") ?? "Intel CPU"
        self.brandString = rawBrand

        if let parsed = CPUMonitor.parseBaseClock(from: rawBrand) {
            self.baseClockLabel = String(format: "%.2f GHz", parsed)
        } else if maxFrequencyGHz > 0 {
            self.baseClockLabel = String(format: "%.2f GHz", maxFrequencyGHz)
        } else {
            self.baseClockLabel = "-"
        }
    }

    func update() -> CPUMetrics {
        let usageSnapshot = readCPUUsage()
        let temp = readTemperature()
        let currentGHz = estimateCurrentFrequencyGHz()

        usageHistory.append(usageSnapshot.overallPercent)

        return CPUMetrics(
            overallUsagePercent: usageSnapshot.overallPercent,
            perCoreUsagePercent: usageSnapshot.perCorePercent,
            temperatureC: temp,
            currentFrequencyGHz: currentGHz,
            maxFrequencyGHz: maxFrequencyGHz,
            baseClockLabel: baseClockLabel,
            physicalCoreCount: physicalCoreCount,
            logicalCoreCount: logicalCoreCount,
            brandString: cleanedBrand(brandString),
            sparkline: usageHistory.values
        )
    }

    private func readCPUUsage() -> (overallPercent: Double, perCorePercent: [Double]) {
        var cpuInfo: processor_info_array_t?
        var numCpuInfo: mach_msg_type_number_t = 0
        var numCPUsU: natural_t = 0

        let result = host_processor_info(
            mach_host_self(),
            PROCESSOR_CPU_LOAD_INFO,
            &numCPUsU,
            &cpuInfo,
            &numCpuInfo
        )

        guard result == KERN_SUCCESS, let cpuInfo else {
            return (overallPercent: 0, perCorePercent: [])
        }

        defer {
            let count = vm_size_t(numCpuInfo) * vm_size_t(MemoryLayout<integer_t>.stride)
            _ = vm_deallocate(mach_task_self_, vm_address_t(bitPattern: cpuInfo), count)
        }

        var currentTicks: [[UInt32]] = []
        currentTicks.reserveCapacity(Int(numCPUsU))

        let stateCount = Int(CPU_STATE_MAX)
        for cpu in 0 ..< Int(numCPUsU) {
            let offset = stateCount * cpu
            let user = UInt32(cpuInfo[offset + Int(CPU_STATE_USER)])
            let system = UInt32(cpuInfo[offset + Int(CPU_STATE_SYSTEM)])
            let idle = UInt32(cpuInfo[offset + Int(CPU_STATE_IDLE)])
            let nice = UInt32(cpuInfo[offset + Int(CPU_STATE_NICE)])
            currentTicks.append([user, system, idle, nice])
        }

        guard let previousTicks else {
            self.previousTicks = currentTicks
            return (overallPercent: 0, perCorePercent: Array(repeating: 0, count: Int(numCPUsU)))
        }

        var perCore: [Double] = []
        perCore.reserveCapacity(currentTicks.count)

        var totalDeltaSum: UInt64 = 0
        var idleDeltaSum: UInt64 = 0

        for (index, current) in currentTicks.enumerated() {
            guard index < previousTicks.count else {
                perCore.append(0)
                continue
            }

            let previous = previousTicks[index]
            let userDelta = UInt64(max(0, Int64(current[0]) - Int64(previous[0])))
            let systemDelta = UInt64(max(0, Int64(current[1]) - Int64(previous[1])))
            let idleDelta = UInt64(max(0, Int64(current[2]) - Int64(previous[2])))
            let niceDelta = UInt64(max(0, Int64(current[3]) - Int64(previous[3])))

            let totalDelta = userDelta + systemDelta + idleDelta + niceDelta
            totalDeltaSum += totalDelta
            idleDeltaSum += idleDelta

            let usage = totalDelta > 0
                ? (1.0 - Double(idleDelta) / Double(totalDelta)) * 100.0
                : 0
            perCore.append(usage)
        }

        self.previousTicks = currentTicks

        let overall = totalDeltaSum > 0
            ? (1.0 - Double(idleDeltaSum) / Double(totalDeltaSum)) * 100.0
            : 0

        return (overallPercent: overall, perCorePercent: perCore)
    }

    private func readTemperature() -> Double {
        guard let smcReader else {
            return 0
        }

        let primary = smcReader.readSP78("TC0P")
        if primary > 0 {
            return primary
        }

        return smcReader.readSP78("TC0F")
    }

    private func estimateCurrentFrequencyGHz() -> Double {
        if let smcReader {
            let dc0f = smcReader.readKey("DC0F")
            if dc0f.count >= 2 {
                let raw = (UInt16(dc0f[0]) << 8) | UInt16(dc0f[1])
                let ghz = Double(raw) / 1000.0
                if ghz > 0.1 {
                    if maxFrequencyGHz > 0 {
                        return min(ghz, maxFrequencyGHz)
                    }
                    return ghz
                }
            }
        }

        let thermalLevel = CPUMonitor.sysctlInt("machdep.xcpm.cpu_thermal_level")
        let throttleFraction = max(0.0, min(Double(thermalLevel) / 100.0, 1.0))

        guard maxFrequencyGHz > 0 else {
            return CPUMonitor.parseBaseClock(from: brandString) ?? 0
        }

        return maxFrequencyGHz * (1.0 - throttleFraction)
    }

    private func cleanedBrand(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "Intel(R) Core(TM) ", with: "")
            .replacingOccurrences(of: " CPU", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func parseBaseClock(from brand: String) -> Double? {
        let pattern = "@\\s*([0-9]+(?:\\.[0-9]+)?)GHz"
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return nil
        }

        let range = NSRange(location: 0, length: brand.utf16.count)
        guard let match = regex.firstMatch(in: brand, options: [], range: range),
              match.numberOfRanges > 1,
              let valueRange = Range(match.range(at: 1), in: brand)
        else {
            return nil
        }

        return Double(brand[valueRange])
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

    private static func sysctlInt(_ name: String) -> Int {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else {
            return 0
        }
        return Int(value)
    }

    private static func sysctlUInt64(_ name: String) -> UInt64 {
        var value: UInt64 = 0
        var size = MemoryLayout<UInt64>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else {
            return 0
        }
        return value
    }
}
