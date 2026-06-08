import Foundation
import Darwin

final class RAMMonitor {
    private let totalBytes: UInt64
    private let speedLabel: String
    private let slotsLabel: String
    private var usageHistory = RollingBuffer<Double>(capacity: 60)

    init() {
        self.totalBytes = RAMMonitor.sysctlUInt64("hw.memsize")
        let cached = RAMMonitor.readMemoryProfilerSnapshot()
        self.speedLabel = cached.speedLabel
        self.slotsLabel = cached.slotsLabel
    }

    func update() -> RAMMetrics {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)

        let status: kern_return_t = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { reboundPointer in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, reboundPointer, &count)
            }
        }

        guard status == KERN_SUCCESS else {
            return RAMMetrics(
                totalBytes: totalBytes,
                speedLabel: speedLabel,
                slotsLabel: slotsLabel,
                sparkline: usageHistory.values
            )
        }

        let pageSize = UInt64(vm_kernel_page_size)
        let wired = UInt64(stats.wire_count) * pageSize
        let active = UInt64(stats.active_count) * pageSize
        let inactive = UInt64(stats.inactive_count) * pageSize
        let compressed = UInt64(stats.compressor_page_count) * pageSize
        let free = UInt64(stats.free_count) * pageSize

        let used = wired + active + compressed
        let committed = active + wired + compressed + inactive
        let usedPercent = totalBytes > 0 ? (Double(used) / Double(totalBytes)) * 100.0 : 0

        usageHistory.append(usedPercent)

        return RAMMetrics(
            totalBytes: totalBytes,
            usedBytes: used,
            wiredBytes: wired,
            activeBytes: active,
            inactiveBytes: inactive,
            compressedBytes: compressed,
            freeBytes: free,
            committedBytes: committed,
            usedPercent: usedPercent,
            speedLabel: speedLabel,
            slotsLabel: slotsLabel,
            sparkline: usageHistory.values
        )
    }

    private static func readMemoryProfilerSnapshot() -> (speedLabel: String, slotsLabel: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPMemoryDataType", "-json"]

        let outputPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = Pipe()

        do {
            try process.run()
            process.waitUntilExit()

            guard process.terminationStatus == 0 else {
                return ("Unknown", "-")
            }

            let data = outputPipe.fileHandleForReading.readDataToEndOfFile()
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let memorySection = (root["SPMemoryDataType"] as? [[String: Any]])?.first
            else {
                return ("Unknown", "-")
            }

            let items = memorySection["_items"] as? [[String: Any]] ?? []
            let slotCount = items.count
            let filledCount = items.filter {
                let value = (($0["dimm_size"] as? String) ?? "").lowercased()
                return !value.isEmpty && value != "empty"
            }.count

            let speed = items.compactMap { $0["dimm_speed"] as? String }
                .first(where: { !$0.isEmpty })
                ?? (memorySection["dimm_speed"] as? String)
                ?? "Unknown"

            let slots = slotCount > 0 ? "\(filledCount) / \(slotCount)" : "-"
            return (speed, slots)
        } catch {
            return ("Unknown", "-")
        }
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
