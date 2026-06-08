import Foundation
import IOKit
import IOKit.ps

final class BatteryMonitor {
    func update() -> BatteryMetrics {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMPowerSource"))
        guard service != 0 else {
            return BatteryMetrics(isPresent: false)
        }
        defer { IOObjectRelease(service) }

        var unmanaged: Unmanaged<CFMutableDictionary>?
        let status = IORegistryEntryCreateCFProperties(service, &unmanaged, kCFAllocatorDefault, 0)
        guard status == KERN_SUCCESS,
              let dictionary = unmanaged?.takeRetainedValue() as? [String: Any]
        else {
            return BatteryMetrics(isPresent: false)
        }

        let currentCapacityRaw = intValue(dictionary["CurrentCapacity"])
        let maxCapacityRaw = intValue(dictionary["MaxCapacity"])
        let currentPercent = batteryPercent(current: currentCapacityRaw, max: maxCapacityRaw)
        let isCharging = boolValue(dictionary["IsCharging"])
        let externalConnected = boolValue(dictionary["ExternalConnected"])
        let fullyCharged = boolValue(dictionary["FullyCharged"])

        let voltage = Double(intValue(dictionary["Voltage"])) / 1000.0
        let amperage = Double(intValue(dictionary["Amperage"])) / 1000.0
        let instantAmperage = Double(intValue(dictionary["InstantAmperage"])) / 1000.0
        let temperature = Double(intValue(dictionary["Temperature"])) / 100.0

        let cycleCount = intValue(dictionary["CycleCount"])
        let designCapacity = intValue(dictionary["DesignCapacity"])
        let rawMaxCapacity = intValue(dictionary["AppleRawMaxCapacity"])
        let batteryHealthText = (dictionary["BatteryHealth"] as? String)
            ?? inferredHealth(designCapacity: designCapacity, rawMaxCapacity: rawMaxCapacity)

        let wear = batteryWear(designCapacity: designCapacity, rawMaxCapacity: rawMaxCapacity)
        let power = voltage * abs(amperage)
        let timeRemaining = readTimeRemainingMinutes()
        let plan = readPowerPlan(onAC: externalConnected, isCharging: isCharging)

        return BatteryMetrics(
            isPresent: true,
            currentCapacityPercent: currentPercent,
            maxCapacityPercent: 100,
            isCharging: isCharging,
            externalConnected: externalConnected,
            fullyCharged: fullyCharged,
            voltageV: voltage,
            amperageA: amperage,
            instantAmperageA: instantAmperage,
            temperatureC: temperature,
            cycleCount: cycleCount,
            designCapacitymAh: designCapacity,
            rawMaxCapacitymAh: rawMaxCapacity,
            batteryHealthText: batteryHealthText,
            powerWatts: power,
            timeRemainingMinutes: timeRemaining,
            wearPercent: wear * 100.0,
            powerPlan: plan
        )
    }

    private func batteryPercent(current: Int, max maxCapacity: Int) -> Int {
        guard current >= 0 else {
            return 0
        }

        guard maxCapacity > 0 else {
            return Swift.max(0, Swift.min(current, 100))
        }

        let percent = (Double(current) / Double(maxCapacity)) * 100.0
        return Swift.max(0, Swift.min(Int(percent.rounded()), 100))
    }

    private func readTimeRemainingMinutes() -> Int? {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let sources = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]

        guard let first = sources.first,
              let description = IOPSGetPowerSourceDescription(info, first)?.takeUnretainedValue() as? [String: Any]
        else {
            return nil
        }

        if let toFull = description[kIOPSTimeToFullChargeKey as String] as? Int, toFull >= 0 {
            return toFull
        }

        if let toEmpty = description[kIOPSTimeToEmptyKey as String] as? Int, toEmpty >= 0 {
            return toEmpty
        }

        return nil
    }

    private func readPowerPlan(onAC: Bool, isCharging: Bool) -> String {
        guard onAC else {
            return "Power Saver"
        }

        if ProcessInfo.processInfo.isLowPowerModeEnabled {
            return "Power Saver"
        }

        if isCharging {
            return "Balanced"
        }

        return "High Performance"
    }

    private func batteryWear(designCapacity: Int, rawMaxCapacity: Int) -> Double {
        guard designCapacity > 0, rawMaxCapacity > 0 else {
            return 0
        }

        let ratio = Double(rawMaxCapacity) / Double(designCapacity)
        return max(0.0, min(1.0, 1.0 - ratio))
    }

    private func inferredHealth(designCapacity: Int, rawMaxCapacity: Int) -> String {
        let wear = batteryWear(designCapacity: designCapacity, rawMaxCapacity: rawMaxCapacity)
        return wear < 0.2 ? "Good" : "Service Recommended"
    }

    private func intValue(_ value: Any?, defaultValue: Int = 0) -> Int {
        switch value {
        case let number as NSNumber:
            return number.intValue
        case let string as String:
            return Int(string) ?? defaultValue
        default:
            return defaultValue
        }
    }

    private func boolValue(_ value: Any?) -> Bool {
        switch value {
        case let boolean as Bool:
            return boolean
        case let number as NSNumber:
            return number.boolValue
        case let string as String:
            return NSString(string: string).boolValue
        default:
            return false
        }
    }
}
