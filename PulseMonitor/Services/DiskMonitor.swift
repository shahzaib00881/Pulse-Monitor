import Foundation
import IOKit

final class DiskMonitor {
    private let smcReader: SMCReader?

    private var previousTotalReadBytes: UInt64 = 0
    private var previousTotalWrittenBytes: UInt64 = 0
    private var previousSampleDate: Date = Date()

    private var cachedSmart: SmartStatusMetrics = SmartStatusMetrics()
    private var lastSmartRefresh: Date = .distantPast

    init(smcReader: SMCReader?) {
        self.smcReader = smcReader

        let totals = readMediaStatisticsTotals()
        self.previousTotalReadBytes = totals.read
        self.previousTotalWrittenBytes = totals.written
        self.previousSampleDate = Date()
    }

    func update() -> (disks: [DiskMetrics], smartStatus: SmartStatusMetrics) {
        let now = Date()
        let totals = readMediaStatisticsTotals()
        let elapsed = max(now.timeIntervalSince(previousSampleDate), 0.001)

        let readDelta = totals.read >= previousTotalReadBytes
            ? totals.read - previousTotalReadBytes
            : 0
        let writeDelta = totals.written >= previousTotalWrittenBytes
            ? totals.written - previousTotalWrittenBytes
            : 0

        let readPerSecond = Double(readDelta) / elapsed
        let writePerSecond = Double(writeDelta) / elapsed

        previousTotalReadBytes = totals.read
        previousTotalWrittenBytes = totals.written
        previousSampleDate = now

        if now.timeIntervalSince(lastSmartRefresh) >= 30 {
            cachedSmart = readSmartStatus()
            lastSmartRefresh = now
        }

        let volumes = mountedPhysicalVolumes()
        let diskMetrics: [DiskMetrics] = volumes.map { volume in
            let used = max(0, volume.total - volume.available)
            let usedPercent = volume.total > 0 ? (Double(used) / Double(volume.total)) * 100.0 : 0

            return DiskMetrics(
                id: volume.path,
                name: volume.name,
                mountPath: volume.path,
                totalBytes: volume.total,
                availableBytes: volume.available,
                usedBytes: used,
                usedPercent: usedPercent,
                readBytesPerSecond: readPerSecond,
                writeBytesPerSecond: writePerSecond,
                totalBytesRead: totals.read,
                totalBytesWritten: totals.written,
                temperatureC: cachedSmart.hasTemperatureData ? cachedSmart.temperatureC : 0,
                reallocatedSectors: cachedSmart.reallocatedSectors,
                powerOnHours: cachedSmart.powerOnHours,
                health: cachedSmart.overallHealth
            )
        }

        return (diskMetrics, cachedSmart)
    }

    private func mountedPhysicalVolumes() -> [(name: String, path: String, total: UInt64, available: UInt64)] {
        let keys: [URLResourceKey] = [
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityKey,
            .volumeNameKey,
            .volumeIsRemovableKey
        ]

        guard let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: keys,
            options: .skipHiddenVolumes
        ) else {
            return []
        }

        let filtered = urls.compactMap { url -> (String, String, UInt64, UInt64)? in
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else {
                return nil
            }

            let path = url.path
            if path.hasPrefix("/dev") || path.hasPrefix("/private/var/folders") {
                return nil
            }

            if values.volumeIsRemovable == true {
                return nil
            }

            guard let total = values.volumeTotalCapacity,
                  let available = values.volumeAvailableCapacity,
                  total > 0
            else {
                return nil
            }

            let name = values.volumeName ?? (path == "/" ? "Macintosh HD" : url.lastPathComponent)
            return (name, path, UInt64(total), UInt64(available))
        }

        return filtered
    }

    private func readMediaStatisticsTotals() -> (read: UInt64, written: UInt64) {
        let driverTotals = aggregateStatistics(
            matchingClass: "IOBlockStorageDriver",
            readKeys: ["Bytes (Read)", "Bytes Read", "Bytes read from block device"],
            writeKeys: ["Bytes (Write)", "Bytes Written", "Bytes written to block device"]
        )

        if driverTotals.read > 0 || driverTotals.written > 0 {
            return driverTotals
        }

        return aggregateStatistics(
            matchingClass: "AppleAPFSContainer",
            readKeys: ["Bytes read from block device", "Bytes (Read)", "Bytes Read"],
            writeKeys: ["Bytes written to block device", "Bytes (Write)", "Bytes Written"]
        )
    }

    private func aggregateStatistics(
        matchingClass: String,
        readKeys: [String],
        writeKeys: [String]
    ) -> (read: UInt64, written: UInt64) {
        var iterator: io_iterator_t = 0
        let status = IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching(matchingClass),
            &iterator
        )

        guard status == KERN_SUCCESS else {
            return (0, 0)
        }

        defer { IOObjectRelease(iterator) }

        var totalRead: UInt64 = 0
        var totalWritten: UInt64 = 0

        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }

            guard let props = propertiesDictionary(for: service),
                  let stats = props["Statistics"] as? [String: Any]
            else {
                continue
            }

            totalRead += metricUInt64(in: stats, keys: readKeys) ?? 0
            totalWritten += metricUInt64(in: stats, keys: writeKeys) ?? 0
        }

        return (totalRead, totalWritten)
    }

    private struct DriverErrorSnapshot {
        var readErrors: Int = 0
        var writeErrors: Int = 0
        var readRetries: Int = 0
        var writeRetries: Int = 0

        var totalErrors: Int {
            readErrors + writeErrors
        }

        var totalRetries: Int {
            readRetries + writeRetries
        }
    }

    private func readSmartStatus() -> SmartStatusMetrics {
        let driverErrors = readDriverErrorSnapshot()

        var iterator: io_iterator_t = 0
        let status = IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("IOBlockStorageDriver"),
            &iterator
        )

        guard status == KERN_SUCCESS else {
            return fallbackSmartStatus()
        }

        defer { IOObjectRelease(iterator) }

        var reallocatedSectors: Int?
        var powerOnHours: Int?
        var temperature: Double?

        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }

            guard let props = propertiesDictionary(for: service) else {
                continue
            }

            if let smart = findSmartDictionary(in: props) {
                if let metric = metricInt(in: smart, keys: ["Reallocated Sector Count", "Reallocated_Event_Count"]) {
                    reallocatedSectors = max(reallocatedSectors ?? metric, metric)
                }

                if let metric = metricInt(in: smart, keys: ["Power_On_Hours", "Power On Hours"]) {
                    powerOnHours = max(powerOnHours ?? metric, metric)
                }

                if let metric = metricInt(in: smart, keys: ["Temperature_Celsius", "Temperature", "Drive Temperature"]) {
                    temperature = max(temperature ?? Double(metric), Double(metric))
                }
            }

            if reallocatedSectors == nil,
               let metric = metricIntRecursively(in: props, keys: ["Reallocated Sector Count", "Reallocated_Event_Count"]) {
                reallocatedSectors = metric
            }

            if powerOnHours == nil,
               let metric = metricIntRecursively(in: props, keys: ["Power_On_Hours", "Power On Hours"]) {
                powerOnHours = metric
            }

            if temperature == nil,
               let metric = metricIntRecursively(in: props, keys: ["Temperature_Celsius", "Temperature", "Drive Temperature"]) {
                temperature = Double(metric)
            }
        }

        if reallocatedSectors == nil, let driverErrors {
            reallocatedSectors = max(0, driverErrors.totalErrors)
        }

        if powerOnHours == nil {
            powerOnHours = Int(ProcessInfo.processInfo.systemUptime / 3600.0)
        }

        if temperature == nil {
            let smcTemp = smcTemperatureFallback()
            if smcTemp > 0 {
                temperature = smcTemp
            }
        }

        let hasReallocatedData = reallocatedSectors != nil
        let hasPowerOnHoursData = powerOnHours != nil
        let hasTemperatureData = temperature != nil

        let reallocatedValue = reallocatedSectors ?? 0
        let powerOnHoursValue = powerOnHours ?? 0
        let tempValue = temperature ?? 0

        let health: String
        let driveStatus: String

        let hasDriverErrors = (driverErrors?.totalErrors ?? 0) > 0 || (driverErrors?.totalRetries ?? 0) > 0

        if hasDriverErrors || reallocatedValue > 0 {
            health = "Warning"
            driveStatus = "Check Drive"
        } else if hasTemperatureData {
            health = tempValue > 65 ? "Warning" : "Good"
            driveStatus = tempValue > 65 ? "Check Drive" : "OK"
        } else {
            health = "Good"
            driveStatus = "OK"
        }

        return SmartStatusMetrics(
            overallHealth: health,
            reallocatedSectors: reallocatedValue,
            powerOnHours: powerOnHoursValue,
            temperatureC: tempValue,
            driveStatus: driveStatus,
            hasReallocatedData: hasReallocatedData,
            hasPowerOnHoursData: hasPowerOnHoursData,
            hasTemperatureData: hasTemperatureData
        )
    }

    private func fallbackSmartStatus() -> SmartStatusMetrics {
        let temp = smcTemperatureFallback()
        let hasTemp = temp > 0
        let uptimeHours = Int(ProcessInfo.processInfo.systemUptime / 3600.0)

        return SmartStatusMetrics(
            overallHealth: hasTemp ? "Good" : "Good",
            reallocatedSectors: 0,
            powerOnHours: uptimeHours,
            temperatureC: temp,
            driveStatus: "OK",
            hasReallocatedData: true,
            hasPowerOnHoursData: true,
            hasTemperatureData: hasTemp
        )
    }

    private func smcTemperatureFallback() -> Double {
        guard let smcReader else {
            return 0
        }

        let keys = ["TH0P", "Te0T", "TH0O", "Tm0P", "TB0T", "TW0P", "TC0P", "TG0P"]
        for key in keys {
            let value = smcReader.readSP78(key)
            if value > 0 {
                return value
            }
        }

        return 0
    }

    private func findSmartDictionary(in dictionary: [String: Any]) -> [String: Any]? {
        if let direct = dictionary["SMART Data"] as? [String: Any] {
            return direct
        }

        for value in dictionary.values {
            if let nested = value as? [String: Any], let smart = findSmartDictionary(in: nested) {
                return smart
            }

            if let nestedArray = value as? [[String: Any]] {
                for nested in nestedArray {
                    if let smart = findSmartDictionary(in: nested) {
                        return smart
                    }
                }
            }
        }

        return nil
    }

    private func readDriverErrorSnapshot() -> DriverErrorSnapshot? {
        var iterator: io_iterator_t = 0
        let status = IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("IOBlockStorageDriver"),
            &iterator
        )

        guard status == KERN_SUCCESS else {
            return nil
        }

        defer { IOObjectRelease(iterator) }

        var snapshot = DriverErrorSnapshot()
        var foundService = false

        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }

            guard let props = propertiesDictionary(for: service),
                  let stats = props["Statistics"] as? [String: Any]
            else {
                continue
            }

            foundService = true
            snapshot.readErrors += valueAsInt(stats["Errors (Read)"]) ?? 0
            snapshot.writeErrors += valueAsInt(stats["Errors (Write)"]) ?? 0
            snapshot.readRetries += valueAsInt(stats["Retries (Read)"]) ?? 0
            snapshot.writeRetries += valueAsInt(stats["Retries (Write)"]) ?? 0
        }

        return foundService ? snapshot : nil
    }

    private func metricUInt64(in dictionary: [String: Any], keys: [String]) -> UInt64? {
        for key in keys {
            if let value = valueAsUInt64(dictionary[key]) {
                return value
            }
        }
        return nil
    }

    private func metricInt(in dictionary: [String: Any], keys: [String]) -> Int? {
        for key in keys {
            if let value = valueAsInt(dictionary[key]) {
                return value
            }
        }
        return nil
    }

    private func metricIntRecursively(in any: Any, keys: [String]) -> Int? {
        if let dictionary = any as? [String: Any] {
            if let direct = metricInt(in: dictionary, keys: keys) {
                return direct
            }

            for value in dictionary.values {
                if let nested = metricIntRecursively(in: value, keys: keys) {
                    return nested
                }
            }
        } else if let array = any as? [Any] {
            for item in array {
                if let nested = metricIntRecursively(in: item, keys: keys) {
                    return nested
                }
            }
        }

        return nil
    }

    private func propertiesDictionary(for service: io_registry_entry_t) -> [String: Any]? {
        var unmanaged: Unmanaged<CFMutableDictionary>?
        let status = IORegistryEntryCreateCFProperties(service, &unmanaged, kCFAllocatorDefault, 0)
        guard status == KERN_SUCCESS, let unmanaged else {
            return nil
        }

        return unmanaged.takeRetainedValue() as? [String: Any]
    }

    private func valueAsUInt64(_ value: Any?) -> UInt64? {
        switch value {
        case let number as NSNumber:
            return number.uint64Value
        case let string as String:
            return UInt64(string)
        case let dictionary as [String: Any]:
            return valueAsUInt64(dictionary["value"]) ?? valueAsUInt64(dictionary["raw"]) ?? valueAsUInt64(dictionary["current"])
        default:
            return nil
        }
    }

    private func valueAsInt(_ value: Any?) -> Int? {
        switch value {
        case let number as NSNumber:
            return number.intValue
        case let string as String:
            return Int(string)
        case let dictionary as [String: Any]:
            return valueAsInt(dictionary["value"]) ?? valueAsInt(dictionary["raw"]) ?? valueAsInt(dictionary["Current"]) ?? valueAsInt(dictionary["current"])
        default:
            return nil
        }
    }
}
