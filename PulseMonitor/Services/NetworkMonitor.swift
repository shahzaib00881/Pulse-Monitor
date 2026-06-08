import CoreWLAN
import Foundation
import Darwin

final class NetworkMonitor {
    private struct InterfaceSnapshot {
        var name: String
        var ipAddress: String
        var inputBytes: UInt64
        var outputBytes: UInt64
    }

    private var previousCounters: [String: (input: UInt64, output: UInt64, date: Date)] = [:]
    private var downloadHistory = RollingBuffer<Double>(capacity: 60)
    private var uploadHistory = RollingBuffer<Double>(capacity: 60)

    private var cachedLatencyMs: Double?
    private var lastPingDate: Date = .distantPast

    func update() -> NetworkMetrics {
        let now = Date()

        guard let active = activeInterfaceSnapshot() else {
            return NetworkMetrics(
                interfaceName: "Offline",
                ipAddress: "-",
                latencyMs: cachedLatencyMs,
                sparklineDownload: downloadHistory.values,
                sparklineUpload: uploadHistory.values
            )
        }

        let previous = previousCounters[active.name]
        let elapsed = previous.map { max(now.timeIntervalSince($0.date), 0.001) } ?? 1.5

        let download = previous.map {
            active.inputBytes >= $0.input ? Double(active.inputBytes - $0.input) / elapsed : 0
        } ?? 0

        let upload = previous.map {
            active.outputBytes >= $0.output ? Double(active.outputBytes - $0.output) / elapsed : 0
        } ?? 0

        previousCounters[active.name] = (active.inputBytes, active.outputBytes, now)

        downloadHistory.append(download)
        uploadHistory.append(upload)

        var ssid: String?
        var rssi: Int?
        var signal: String?
        var txRate: Double?

        if active.name == "en0", let wifi = CWWiFiClient.shared().interface(withName: "en0") {
            ssid = wifi.ssid()
            let rssiValue = wifi.rssiValue()
            rssi = rssiValue
            signal = signalQualityLabel(for: rssiValue)

            let rate = wifi.transmitRate()
            if rate > 0 {
                txRate = rate
            }
        }

        if now.timeIntervalSince(lastPingDate) >= 5 {
            cachedLatencyMs = pingLatency()
            lastPingDate = now
        }

        return NetworkMetrics(
            interfaceName: active.name,
            ipAddress: active.ipAddress,
            downloadBytesPerSecond: download,
            uploadBytesPerSecond: upload,
            ssid: ssid,
            rssi: rssi,
            signalQuality: signal,
            transmitRateMbps: txRate,
            latencyMs: cachedLatencyMs,
            sparklineDownload: downloadHistory.values,
            sparklineUpload: uploadHistory.values
        )
    }

    private func activeInterfaceSnapshot() -> InterfaceSnapshot? {
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0, let first = pointer else {
            return nil
        }

        defer { freeifaddrs(pointer) }

        var ipv4ByName: [String: String] = [:]
        var countersByName: [String: (input: UInt64, output: UInt64)] = [:]
        var runningNames = Set<String>()

        var current: UnsafeMutablePointer<ifaddrs>? = first
        while let node = current {
            let interface = node.pointee
            let name = String(cString: interface.ifa_name)

            if name == "lo0" {
                current = interface.ifa_next
                continue
            }

            let flags = Int32(interface.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isRunning = (flags & IFF_RUNNING) != 0

            guard isUp, isRunning, let address = interface.ifa_addr else {
                current = interface.ifa_next
                continue
            }

            runningNames.insert(name)

            switch Int32(address.pointee.sa_family) {
            case AF_INET:
                ipv4ByName[name] = ipAddressString(from: address)
            case AF_LINK:
                let data = byteCounters(from: interface.ifa_data)
                countersByName[name] = data
            default:
                break
            }

            current = interface.ifa_next
        }

        let orderedNames = preferredOrder(from: runningNames)

        for name in orderedNames {
            let counters = countersByName[name] ?? (0, 0)
            if counters.input > 0 || counters.output > 0 || ipv4ByName[name] != nil {
                return InterfaceSnapshot(
                    name: name,
                    ipAddress: ipv4ByName[name] ?? "-",
                    inputBytes: counters.input,
                    outputBytes: counters.output
                )
            }
        }

        return nil
    }

    private func preferredOrder(from names: Set<String>) -> [String] {
        var ordered: [String] = []

        if names.contains("en0") {
            ordered.append("en0")
        }
        if names.contains("en1") {
            ordered.append("en1")
        }

        ordered.append(contentsOf: names.filter { $0 != "en0" && $0 != "en1" }.sorted())
        return ordered
    }

    private func byteCounters(from rawPointer: UnsafeMutableRawPointer?) -> (input: UInt64, output: UInt64) {
        guard let rawPointer else {
            return (0, 0)
        }

        let data = rawPointer.assumingMemoryBound(to: if_data.self).pointee
        return (UInt64(data.ifi_ibytes), UInt64(data.ifi_obytes))
    }

    private func ipAddressString(from address: UnsafePointer<sockaddr>) -> String {
        var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        let result = getnameinfo(
            address,
            socklen_t(address.pointee.sa_len),
            &hostname,
            socklen_t(hostname.count),
            nil,
            0,
            NI_NUMERICHOST
        )

        guard result == 0 else {
            return "-"
        }

        return String(cString: hostname)
    }

    private func signalQualityLabel(for rssi: Int) -> String {
        if rssi >= -50 {
            return "Excellent"
        }
        if rssi >= -60 {
            return "Good"
        }
        if rssi >= -70 {
            return "Fair"
        }
        return "Weak"
    }

    private func pingLatency() -> Double? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/sbin/ping")
        process.arguments = ["-c", "1", "-W", "500", "8.8.8.8"]

        let output = Pipe()
        process.standardOutput = output
        process.standardError = Pipe()

        do {
            try process.run()
            process.waitUntilExit()

            guard process.terminationStatus == 0 else {
                return nil
            }

            let data = output.fileHandleForReading.readDataToEndOfFile()
            guard let text = String(data: data, encoding: .utf8) else {
                return nil
            }

            let pattern = "time=([0-9]+(?:\\.[0-9]+)?)"
            guard let regex = try? NSRegularExpression(pattern: pattern) else {
                return nil
            }

            let range = NSRange(location: 0, length: text.utf16.count)
            guard let match = regex.firstMatch(in: text, options: [], range: range),
                  match.numberOfRanges > 1,
                  let valueRange = Range(match.range(at: 1), in: text)
            else {
                return nil
            }

            return Double(text[valueRange])
        } catch {
            return nil
        }
    }
}
