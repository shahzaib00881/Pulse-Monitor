import Foundation
import IOKit
import Metal

final class GPUMonitor {
    private struct AcceleratorSnapshot {
        var utilizationPercent: Double
        var vramUsedBytes: UInt64
        var vramTotalBytes: UInt64
        var coreClockGHz: Double
        var isIntegratedHint: Bool
    }

    private let smcReader: SMCReader?
    private var usageHistory = RollingBuffer<Double>(capacity: 60)

    init(smcReader: SMCReader?) {
        self.smcReader = smcReader
    }

    func update() -> GPUMetrics {
        var devices = metalDevices()
        let snapshots = acceleratorSnapshots()

        var integratedPool = snapshots.filter { $0.isIntegratedHint }
        var discretePool = snapshots.filter { !$0.isIntegratedHint }

        for index in devices.indices {
            let match: AcceleratorSnapshot?
            if devices[index].isIntegrated {
                if !integratedPool.isEmpty {
                    match = integratedPool.removeFirst()
                } else if !discretePool.isEmpty {
                    match = discretePool.removeFirst()
                } else {
                    match = nil
                }
            } else {
                if !discretePool.isEmpty {
                    match = discretePool.removeFirst()
                } else if !integratedPool.isEmpty {
                    match = integratedPool.removeFirst()
                } else {
                    match = nil
                }
            }

            if let match {
                devices[index].utilizationPercent = match.utilizationPercent
                devices[index].vramUsedBytes = match.vramUsedBytes
                devices[index].coreClockGHz = match.coreClockGHz
                if match.vramTotalBytes > 0 {
                    devices[index].vramTotalBytes = match.vramTotalBytes
                }
            }

            devices[index].temperatureC = readTemperature(isIntegrated: devices[index].isIntegrated)
        }

        let overallUsage = devices.map(\.utilizationPercent).max() ?? 0
        let overallTemp = devices.map(\.temperatureC).filter { $0 > 0 }.max() ?? 0

        usageHistory.append(overallUsage)

        return GPUMetrics(
            devices: devices,
            overallUsagePercent: overallUsage,
            overallTemperatureC: overallTemp,
            sparkline: usageHistory.values
        )
    }

    private func metalDevices() -> [GPUDeviceMetrics] {
        var all: [MTLDevice] = []

        if #available(macOS 10.13, *) {
            all = MTLCopyAllDevices()
        }

        if all.isEmpty, let defaultDevice = MTLCreateSystemDefaultDevice() {
            all = [defaultDevice]
        }

        return all.map { device in
            GPUDeviceMetrics(
                name: device.name,
                isIntegrated: device.isLowPower,
                utilizationPercent: 0,
                temperatureC: 0,
                vramUsedBytes: 0,
                vramTotalBytes: UInt64(device.recommendedMaxWorkingSetSize),
                coreClockGHz: 0
            )
        }
    }

    private func acceleratorSnapshots() -> [AcceleratorSnapshot] {
        var iterator: io_iterator_t = 0
        let status = IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("IOAccelerator"),
            &iterator
        )

        guard status == KERN_SUCCESS else {
            return []
        }

        defer { IOObjectRelease(iterator) }

        var snapshots: [AcceleratorSnapshot] = []

        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }

            guard let props = propertiesDictionary(for: service) else {
                continue
            }

            let perf = props["PerformanceStatistics"] as? [String: Any] ?? [:]
            let ioClass = (props["IOClass"] as? String) ?? ""
            let util = valueAsDouble(perf["Device Utilization %"]) ?? min((valueAsDouble(perf["hardwareWaitTime"]) ?? 0) * 100.0, 100.0)
            let usedShared = valueAsUInt64(perf["In use system memory"]) ?? 0
            let usedDedicated = valueAsUInt64(perf["VRAM Used (bytes)"]) ?? 0
            let used = max(usedShared, usedDedicated)

            let total = valueAsUInt64(props["VRAM,totalMB"]).map { $0 * 1_000_000 }
                ?? valueAsUInt64(props["VRAM,total"])
                ?? 0

            let coreClockMHz = valueAsDouble(perf["Core Clock (MHz)"])
                ?? valueAsDouble(perf["GPU Core Clock (MHz)"])
                ?? 0

            let hintIntegrated = ioClass.localizedCaseInsensitiveContains("Intel")
                || ioClass.localizedCaseInsensitiveContains("IGPU")
                || ioClass.localizedCaseInsensitiveContains("AppleIntel")

            snapshots.append(
                AcceleratorSnapshot(
                    utilizationPercent: max(0, min(util, 100)),
                    vramUsedBytes: used,
                    vramTotalBytes: total,
                    coreClockGHz: coreClockMHz > 0 ? coreClockMHz / 1000.0 : 0,
                    isIntegratedHint: hintIntegrated
                )
            )
        }

        return snapshots
    }

    private func readTemperature(isIntegrated: Bool) -> Double {
        guard let smcReader else {
            return 0
        }

        let keys = isIntegrated
            ? ["TCGC", "TG0P"]
            : ["TGDD", "TG0P", "TGOP"]

        for key in keys {
            let temp = smcReader.readSP78(key)
            if temp > 0 {
                return temp
            }
        }

        return 0
    }

    private func propertiesDictionary(for service: io_registry_entry_t) -> [String: Any]? {
        var unmanaged: Unmanaged<CFMutableDictionary>?
        let status = IORegistryEntryCreateCFProperties(service, &unmanaged, kCFAllocatorDefault, 0)
        guard status == KERN_SUCCESS, let unmanaged else {
            return nil
        }

        return unmanaged.takeRetainedValue() as? [String: Any]
    }

    private func valueAsDouble(_ value: Any?) -> Double? {
        switch value {
        case let number as NSNumber:
            return number.doubleValue
        case let string as String:
            return Double(string)
        default:
            return nil
        }
    }

    private func valueAsUInt64(_ value: Any?) -> UInt64? {
        switch value {
        case let number as NSNumber:
            return number.uint64Value
        case let string as String:
            return UInt64(string)
        default:
            return nil
        }
    }
}
