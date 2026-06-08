Build a native macOS desktop application called "PulseMonitor" — 
a real-time system performance dashboard built EXCLUSIVELY for 
Intel-based Macs (Intel Core i5/i7/i9, with NVIDIA/AMD dGPU or 
Intel iGPU). Do NOT add any Apple Silicon / M-chip code paths, 
arm64 SMC keys, or powermetrics fallbacks. Target: macOS 12 
(Monterey) minimum, macOS 13+ preferred. Stack: Swift 5.9 + SwiftUI.
No third-party packages — use only Apple system frameworks.

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
PROJECT STRUCTURE
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

PulseMonitor/
├── App/
│   └── PulseMonitorApp.swift          ← @main, WindowGroup + MenuBarExtra
├── Views/
│   ├── ContentView.swift              ← root ScrollView + LazyVGrid layout
│   ├── CPUCardView.swift
│   ├── GPUCardView.swift
│   ├── RAMCardView.swift
│   ├── DiskCardView.swift             ← one instance per mounted volume
│   ├── NetworkCardView.swift
│   ├── BatteryCardView.swift
│   ├── FanCardView.swift
│   ├── SystemInfoCardView.swift
│   ├── SmartStatusCardView.swift
│   └── StatusBarView.swift
├── Models/
│   └── SystemMetrics.swift            ← plain structs, all @Published-ready
├── Services/
│   ├── SystemDataStore.swift          ← @MainActor ObservableObject, master store
│   ├── CPUMonitor.swift
│   ├── GPUMonitor.swift
│   ├── RAMMonitor.swift
│   ├── DiskMonitor.swift
│   ├── NetworkMonitor.swift
│   ├── BatteryMonitor.swift
│   ├── FanMonitor.swift
│   └── SMCReader.swift                ← low-level Intel SMC bridge
└── Utilities/
    └── RollingBuffer.swift            ← fixed-capacity array for sparklines

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
TIMING & STORE ARCHITECTURE
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

SystemDataStore is an @MainActor @ObservableObject.
It owns one instance of each monitor service.
It fires a Combine Timer.publish(every: 1.5, on: .main, in: .common)
and on each tick calls every service's update() method synchronously,
then copies results into @Published properties so SwiftUI re-renders.

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
SMC READER — INTEL IMPLEMENTATION (SMCReader.swift)
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

Implement a complete SMCReader class using IOKit with these exact steps:

1. Import IOKit and IOKit.hid.
2. Define C-compatible structs in Swift:
   - SMCVersion (major UInt8, minor UInt8, build UInt8, reserved UInt8, 
     releaseVersion UInt16)
   - SMCPLimitData (version UInt16, length UInt16, cpuPLimit UInt32, 
     gpuPLimit UInt32, memPLimit UInt32)
   - SMCKeyInfoData (dataSize IOByteCount32, dataType UInt32, 
     dataAttributes UInt8)
   - SMCParamStruct: key UInt32, vers SMCVersion, pLimitData SMCPLimitData,
     keyInfo SMCKeyInfoData, padding UInt16, result UInt8, status UInt8,
     data8 UInt8, data32 UInt32, bytes tuple of 32 × UInt8

3. Open the service:
   let service = IOServiceGetMatchingService(
       kIOMasterPortDefault, 
       IOServiceMatching("AppleSMC")
   )
   IOServiceOpen(service, mach_task_self_, 0, &conn)

4. Implement func callSMC(_ input: SMCParamStruct) -> SMCParamStruct
   using IOConnectCallStructMethod with selector 2 (kSMCHandleYPCEvent).

5. Implement func readKey(_ key: String) -> [UInt8]
   - First call: get key info (selector 0 = kSMCGetKeyInfo)
   - Second call: read value (selector 5 = kSMCReadKey)
   - Return the bytes array from the result struct

6. Implement typed readers:
   func readFPE2(_ key: String) -> Double   ← for fan RPM (FPE2 type)
   func readSP78(_ key: String) -> Double   ← for temperature (SP78 type)
   func readUInt8(_ key: String) -> UInt8   ← for counts (FNum etc.)
   
   FPE2 decoding: (UInt16(bytes[0]) << 8 | UInt16(bytes[1])) >> 2
   SP78 decoding: Double(Int16(bytes[0]) << 8 | Int16(bytes[1])) / 256.0

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
CPU MONITOR — INTEL SPECIFIC (CPUMonitor.swift)
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

CPU Usage %:
  Call host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, ...)
  to get per-core tick counts (user, system, idle, nice).
  On each update(), compare delta ticks vs previous snapshot.
  Overall usage = 1.0 - (sum of idle deltas / sum of all deltas).
  Also expose per-core usage array for a possible future per-core view.

CPU Frequency (GHz):
  sysctlbyname("hw.cpufrequency_max", &freq, &size, nil, 0)   ← base max
  For current frequency estimate, read SMC key "DC0F" or compute 
  from performance ratio:
  sysctlbyname("machdep.xcpm.cpu_thermal_level", ...) → thermal headroom
  Display as: currentGHz = maxGHz × (1.0 - thermalThrottle)
  
  Also read nominal frequency label from:
  sysctlbyname("machdep.cpu.brand_string") → parse "@ X.XGHz" substring
  Show this as the "Base Clock" stat.

Thread / Core Count:
  sysctlbyname("hw.logicalcpu", &logical, &size, nil, 0)  ← thread count
  sysctlbyname("hw.physicalcpu", &physical, &size, nil, 0) ← core count
  Display as "16T / 8C" format.

CPU Temperature (Intel SMC keys — x86 only):
  Primary:   "TC0P"  ← CPU Proximity (most reliable on Intel laptops)
  Fallback:  "TC0F"  ← CPU Package (die temperature)
  Also read: "TC1C", "TC2C", "TC3C", "TC4C" for per-core temps 
             if you want to show a core temp breakdown tooltip.
  Use smcReader.readSP78("TC0P") → Double in °C.

CPU Brand String:
  sysctlbyname("machdep.cpu.brand_string") 
  → e.g. "Intel(R) Core(TM) i7-12700H CPU @ 2.30GHz"
  Show the cleaned version as the card subtitle.

Sparkline: Keep last 60 readings in RollingBuffer<Double>.

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
GPU MONITOR — INTEL (CPUCardView uses iGPU + dGPU) 
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

Intel Macs have up to two GPUs: Intel iGPU + NVIDIA/AMD dGPU.
Show both if present, or just the dGPU if discrete is active.

GPU Name:
  Use Metal: MTLCreateSystemDefaultDevice()?.name
  For both GPUs: MTLCopyAllDevices() → iterate, filter by isLowPower
  (isLowPower == true → iGPU, false → dGPU)

GPU Utilization % + VRAM Used:
  Use IOKit IOServiceGetMatchingServices with 
  IOServiceMatching("IOAccelerator").
  For each accelerator entry:
    IORegistryEntryCreateCFProperties → NSDictionary
    Read key "PerformanceStatistics" → nested dictionary:
      "Device Utilization %" → Int (0–100)
      "In use system memory"  → bytes (iGPU uses shared system RAM)
      "VRAM Used (bytes)"     → bytes (dGPU with dedicated VRAM)
      "hardwareWaitTime"      → load indicator fallback
  Match accelerator to MTLDevice by checking "IOClass" key for 
  "NVDAGF100HAL" / "NVDAGK100HAL" (NVIDIA Kepler/Maxwell) or 
  "ATI" / "AMD" prefix for AMD Radeon cards.
  
  Display: "X.X GB / Y GB" for VRAM (convert bytes → GB with /1e9).

GPU Temperature:
  SMC Keys for Intel Mac dGPU:
    NVIDIA dGPU:  "TG0P" ← GPU Proximity
                  "TGDD" ← GPU Die (more accurate)
    AMD dGPU:     "TG0P" or "TGOP"
    Intel iGPU:   "TCGC" ← Intel GPU Core
  Try each key in order; use first non-zero reading.
  smcReader.readSP78("TG0P") → Double in °C.

GPU Clock Speed:
  From IOAccelerator PerformanceStatistics:
    "Core Clock (MHz)" or "GPU Core Clock (MHz)" → convert to GHz.
  Fallback: read from IORegistry key "gpu-core-count" metadata.

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
RAM MONITOR (RAMMonitor.swift)
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

Physical RAM total:
  sysctlbyname("hw.memsize", &total, &size, nil, 0) → UInt64 bytes

RAM Usage Breakdown (use vm_statistics64):
  var stats = vm_statistics64()
  var count = mach_msg_type_number_t(
      MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
  host_statistics64(mach_host_self(), HOST_VM_INFO64, 
                    &stats as! host_info64_t, &count)
  
  let pageSize = UInt64(vm_kernel_page_size)
  wired     = UInt64(stats.wire_count)     * pageSize
  active    = UInt64(stats.active_count)   * pageSize
  inactive  = UInt64(stats.inactive_count) * pageSize
  compressed= UInt64(stats.compressor_page_count) * pageSize
  free      = UInt64(stats.free_count)     * pageSize
  used      = wired + active + compressed
  usedPercent = Double(used) / Double(total)

Committed Memory:
  = active + wired + compressed + inactive (total app footprint)
  
RAM Speed (Intel DDR4/LPDDR3):
  Run Process() with "system_profiler SPMemoryDataType -json"
  Parse JSON → "SPMemoryDataType[0].dimm_speed" → e.g. "3200 MHz"
  Cache this value at startup (it never changes at runtime).

RAM Slots:
  From same system_profiler output:
  Count items in "_items" array under SPMemoryDataType → slot count.
  e.g. "2 / 2" means both slots filled.

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
DISK MONITOR (DiskMonitor.swift)
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

Volume Capacity:
  Use FileManager.default.mountedVolumeURLs(
      includingResourceValuesForKeys: [.volumeTotalCapacityKey,
                                       .volumeAvailableCapacityKey,
                                       .volumeNameKey,
                                       .volumeIsRemovableKey],
      options: .skipHiddenVolumes)
  Filter out non-physical volumes (skip if path starts with /dev, 
  /private/var/folders, or volumeIsRemovable == true).
  Show Macintosh HD (/) and any secondary internal volumes.

Read/Write Speed (bytes/sec):
  Use IOKit stats:
  var props: Unmanaged<CFMutableDictionary>?
  let service = IOServiceGetMatchingService(kIOMasterPortDefault,
      IOServiceMatching(kIOMediaClass))
  IORegistryEntryCreateCFProperties(service, &props, ...)
  Extract "Statistics" dict → "Bytes Read", "Bytes Written" 
  as UInt64. Delta over 1.5s interval → bytes/sec → format as MB/s.
  Alternatively use DiskArbitration to match volumes to IOMedia objects.

Temperature & Health via SMART:
  Use IOKit with IOStorageFamily. Get the IOMedia for each disk.
  Traverse up the IORegistry tree to IOBlockStorageDriver.
  From IOBlockStorageDriver properties read "Statistics" dict.
  For SMART data, look for "SMART Data" in IOBlockStorageDevice.
  Keys to extract:
    "Reallocated Sector Count" → value field (Int)
    "Temperature_Celsius" → current value (Int) in °C
    "Power_On_Hours" → cumulative hours (Int)
    "Reallocated_Event_Count" → Int
  Health = "Good" if reallocated sectors == 0, else "Warning".
  Temperature also readable from SMC: "TH0P" (HDD/SSD proximity).
  For NVMe: "Te0T" or "TH0O" SMC key.

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
NETWORK MONITOR (NetworkMonitor.swift)
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

Active Interface Detection:
  Call getifaddrs() → iterate linked list of ifaddrs.
  Find interface where ifa_flags has IFF_UP | IFF_RUNNING and 
  ifa_addr->sa_family == AF_INET (IPv4). Skip "lo0" (loopback).
  Prefer "en0" (Wi-Fi) then "en1" (Ethernet) then first match.

Download / Upload Speed:
  Read ifa_data cast to (if_data *) → ifi_ibytes and ifi_obytes.
  Store previous snapshot. Delta / elapsed time = bytes/sec.
  Format: if >= 1_000_000 → "X.X MB/s", else "XXX KB/s".

IP Address:
  From the matched ifaddrs entry:
  var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
  getnameinfo(ifa_addr, socklen_t(ifa_addr.pointee.sa_len), 
              &hostname, ...)
  Convert to String.

Wi-Fi Signal Strength (RSSI):
  Import CoreWLAN.
  let iface = CWWiFiClient.shared().interface(withName: "en0")
  rssi = iface?.rssiValue() ?? 0  ← Int in dBm, e.g. -45
  Convert to label:
    rssi >= -50 → "Excellent" (green)
    rssi >= -60 → "Good" (teal)
    rssi >= -70 → "Fair" (orange)
    rssi <  -70 → "Weak" (red)
  Also read: iface?.ssid() for network name.
  iface?.transmitRate() for link speed in Mbps.
  Show "Ethernet" label and skip RSSI if active interface is "en1".

Latency (Ping):
  Run Process() → "/sbin/ping -c 1 -W 500 8.8.8.8"
  Parse output for "time=X.X ms" → extract Double.
  Run this every 5 seconds (not every 1.5s to avoid hammering).

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
BATTERY MONITOR (BatteryMonitor.swift) — INTEL LAPTOPS
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

Use IOKit to open IOPMPowerSource service:
  let service = IOServiceGetMatchingService(kIOMasterPortDefault,
      IOServiceMatching("IOPMPowerSource"))
  IORegistryEntryCreateCFProperties(service, &props, ...)

Read these exact keys from the properties dictionary:
  "CurrentCapacity"       → Int (current charge %)
  "MaxCapacity"           → Int (should be 100 if calibrated)
  "IsCharging"            → Bool
  "ExternalConnected"     → Bool (AC adapter plugged in)
  "FullyCharged"          → Bool
  "Voltage"               → Int in millivolts → divide by 1000.0 → Volts
  "Amperage"              → Int in milliamps  → divide by 1000.0 → Amps
                            NOTE: negative = discharging, positive = charging
  "InstantAmperage"       → Int (real-time draw)
  "Temperature"           → Int in 1/100 °C → divide by 100.0 → °C
  "CycleCount"            → Int (total charge cycles)
  "DesignCapacity"        → Int (mAh, original design capacity)
  "AppleRawMaxCapacity"   → Int (current max mAh after wear)
  "BatteryHealth"         → String: "Good" / "Service Recommended"

Power (Watts) = Voltage (V) × |Amperage (A)|

Estimated Time Remaining:
  let psInfo = IOPSCopyPowerSourcesInfo().takeRetainedValue()
  let psList = IOPSCopyPowerSourcesList(psInfo).takeRetainedValue() 
               as! [CFTypeRef]
  let psDesc = IOPSGetPowerSourceDescription(psInfo, psList[0])
               .takeUnretainedValue() as! [String: Any]
  Read "Time to Empty" or "Time to Full Charge" (minutes as Int).
  Format as "Xh Xm".

Battery Wear %:
  wear = 1.0 - Double(AppleRawMaxCapacity) / Double(DesignCapacity)
  Show as "Battery Health: 94%" in small text under the bar.

Power Plan:
  Read Energy Saver prefs:
  let prefs = IOPMCopyActivePMPreferences()?.takeRetainedValue()
  Check for "ReduceSpeedOnBatteryBelow100" or "DynamicPowerStep" 
  keys → classify as "Power Saver", "Balanced", or "High Performance".
  Simplest: if on AC and not throttled → "Balanced", 
            if on battery → "Power Saver",
            if plugged + high perf profile → "High Performance".

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
FAN MONITOR — INTEL SMC KEYS (FanMonitor.swift)
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

IMPORTANT: These are the exact Intel Mac SMC fan keys.
Do not use any other keys.

Step 1 — Get fan count:
  smcReader.readUInt8("FNum") → UInt8, typically 1 or 2.

Step 2 — For each fan index N (0-based, so "0" and "1"):
  Actual RPM:   "F{N}Ac"  ← FPE2 type → smcReader.readFPE2("F0Ac")
  Minimum RPM:  "F{N}Mn"  ← FPE2 type
  Maximum RPM:  "F{N}Mx"  ← FPE2 type (use as 100% ceiling for gauge)
  Target RPM:   "F{N}Tg"  ← FPE2 type
  Safe RPM:     "F{N}Sf"  ← FPE2 type

Display:
  Fan 0 → label "CPU Fan" 
  Fan 1 → label "GPU Fan" (present on Intel MacBook Pros with dGPU)
  
  Gauge % = actualRPM / maximumRPM × 100
  Show: actual RPM large, min–max range small below.
  Color: green if < 50%, amber if 50–75%, red if > 75% of max.

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
SYSTEM INFO (SystemInfoCardView.swift)
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

macOS Version:
  ProcessInfo.processInfo.operatingSystemVersionString
  → "macOS 13.5 (Build 22G74)"

Mac Model:
  sysctlbyname("hw.model") → e.g. "MacBookPro18,1"
  Map known identifiers to friendly names:
    "MacBookPro18,1" → "MacBook Pro (2021)"
    "MacBookPro15,1" → "MacBook Pro (2018)"
    "Macmini8,1"     → "Mac mini (2018)"
    etc.
  Keep a [String: String] lookup table of at least 20 common Intel models.

CPU Name:
  sysctlbyname("machdep.cpu.brand_string")
  Strip "Intel(R) Core(TM) " prefix for display.
  Show: "i7-12700H @ 2.30GHz"

Uptime:
  ProcessInfo.processInfo.systemUptime → TimeInterval (seconds)
  Format: days = Int(uptime/86400), hours = Int((uptime % 86400)/3600), 
          mins = Int((uptime % 3600)/60)
  Display: "1d 4h 32m"

Last Updated:
  A live clock that updates every 1 second independently via its own
  Timer, showing "HH:MM:SS AM/PM" local time.

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
UI DESIGN — DARK INTEL THEMED
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

Window:
  - Minimum size 920×780pt. Use .windowStyle(.hiddenTitleBar).
  - NSVisualEffectView underlaying everything, material: .fullScreenUI,
    blendingMode: .behindWindow, appearance: NSAppearance(named: .darkAqua)
  - Window background: Color(hex: "#0B0D12")
  - Custom title bar height 44pt: left side shows "⚡ PulseMonitor" 
    in SF Pro Rounded Bold 15pt white. Right: refresh (arrow.clockwise) 
    + gear icon buttons in secondary gray.

Color System (Intel Blue theme):
  - Intel signature blue:  #0071C5  ← use for CPU card accent
  - GPU accent green:      #56C271
  - RAM accent purple:     #B57BFF
  - Disk accent orange:    #FF9500
  - Network accent cyan:   #00B4D8
  - Battery accent yellow: #FFD60A
  - Fan accent sky:        #38BDF8
  - Card bg:               #111318 at 85% opacity
  - Card border:           #FFFFFF14 (white 8%)
  - Primary text:          #F0F2F8
  - Secondary text:        #636878

Card Shell (apply via ViewModifier "PulseCard"):
  RoundedRectangle(cornerRadius: 14)
    .fill(Color(hex:"#111318").opacity(0.85))
    .overlay(RoundedRectangle(cornerRadius:14)
                .stroke(Color.white.opacity(0.08), lineWidth:1))
    .shadow(color:.black.opacity(0.35), radius:16, y:6)

Arc Gauge (reusable ArcGauge view):
  - Draw with Canvas using Path.addArc, startAngle: 135°, endAngle: 45°
    (going clockwise, total sweep 270°).
  - Background arc: strokeColor = white.opacity(0.08), lineWidth 12.
  - Foreground arc: strokeColor = accentColor, lineWidth 12, 
    lineCap .round, trimmed to value/100.
  - Glow effect: add a second foreground arc with lineWidth 20,
    opacity 0.15, same trim → soft glow halo.
  - Center: VStack { Text(valueString).font(.system(size:38, weight:.bold))
                     Text("Utilization").font(.caption).foregroundStyle(.secondary) }
  - Animate trim with .animation(.spring(response:0.6, dampingFraction:0.8))

Sparkline Graph (reusable SparklineView):
  Canvas { context, size in
    // draw 4 horizontal grid lines at 25/50/75/100%
    // draw filled area path (close to bottom)
    // draw stroke path on top
  }
  - Grid lines: Color.white.opacity(0.05), dashed [2,4]
  - Fill: LinearGradient(accentColor.opacity(0.3) → .clear, vertical)
  - Stroke: accentColor, lineWidth 1.5
  - No axis labels on the graph itself; show "60s → 0s" in Text below.
  - Height: 80pt fixed.

Layout (ScrollView + LazyVGrid):
  Use GridItem(.flexible(), spacing:12) columns:
  Row 1: CPU (span 1 col of 2) | GPU (span 1 col of 2)
  Row 2: RAM | Disk-C: | Disk-D:   (3 equal columns)
  Row 3: Network | Battery          (2 equal columns)
  Row 4: Fan Speed | System Info    (2 equal columns)
  Row 5: SMART Status               (full width, 1 column spanning 2 or 3)
  Bottom: ZStack pinned StatusBarView (not in ScrollView)

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
SMART STATUS CARD (SmartStatusCardView.swift)
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

Show 5 status pillars in an HStack evenly spaced:

1. Overall Health   → "Good" (green check) or "Warning" (orange !)
2. Reallocated Sectors → "0" is good, any positive = warning
3. Power-On Hours   → "1,280h" 
4. Temperature      → "46°C" — amber if > 55°C, red if > 65°C
5. Drive Status     → "OK" or "Check Drive"

Each pillar:
  VStack {
    Image(systemName: isGood ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
      .foregroundStyle(isGood ? .green : .orange)
      .font(.title2)
    Text(label).font(.caption).foregroundStyle(.secondary)
    Text(value).font(.subheadline).fontWeight(.semibold)
  }

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
STATUS BAR (StatusBarView.swift)
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

Fixed 44pt strip pinned to window bottom.
Background: Color(hex:"#090B0F"), no blur.
Top edge: 1pt divider Color.white.opacity(0.06).

HStack layout (leading / center / trailing):

LEFT — System health indicator:
  Circle (8pt) with pulsing scale animation (0.8→1.1, repeat forever, 1.2s)
  Color: green if all metrics normal, orange if any warning, red if critical.
  Text: "System Healthy" / "Warning: High CPU Temp" etc.

CENTER — three stat chips (HStack spacing 24):
  "⏱ Uptime: 1d 4h 32m"
  "📥 Read: 1.25 TB"      ← cumulative from disk stats totalBytesRead
  "📤 Written: 890 GB"    ← cumulative totalBytesWritten

RIGHT — animated heartbeat dots:
  HStack(spacing: 3) { ForEach(0..<6) { i in
    Circle()
      .frame(width:5, height:5)
      .foregroundStyle(accentColors[i % accentColors.count])
      .scaleEffect(currentBeat == i ? 1.5 : 0.8)
      .animation(.easeInOut(duration:0.3)
                 .delay(Double(i) * 0.1)
                 .repeatForever(autoreverses:true), ...)
  }}

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
MENU BAR EXTRA
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

In PulseMonitorApp.swift, add alongside WindowGroup:
  MenuBarExtra("⚡ \(cpu)%  \(ram)%  \(gpu)%", 
               systemImage: "waveform.path.ecg") {
    VStack(alignment: .leading, spacing: 6) {
      Text("CPU: \(cpu)% at \(cpuTemp)°C").font(.caption)
      Text("GPU: \(gpu)% at \(gpuTemp)°C").font(.caption)
      Text("RAM: \(ram)%").font(.caption)
      Divider()
      Button("Open PulseMonitor") { openMainWindow() }
      Button("Quit") { NSApp.terminate(nil) }
    }.padding(10).frame(width:200)
  }.menuBarExtraStyle(.window)

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
ENTITLEMENTS & INFO.PLIST (CRITICAL)
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

PulseMonitor.entitlements:
  com.apple.security.app-sandbox              → false
    ↑ REQUIRED. IOKit AppleSMC and raw IORegistry 
      access is BLOCKED if sandbox is on.
  com.apple.security.network.client          → true
  com.apple.security.files.user-selected.read-only → true

Info.plist additions:
  NSLocalNetworkUsageDescription → 
    "PulseMonitor reads network interface statistics."
  No camera/mic keys needed.

In Xcode → Signing & Capabilities:
  Remove "App Sandbox" capability entirely.
  Keep "Hardened Runtime" ON.
  Under Hardened Runtime → check "Disable Library Validation" 
  if IOKit calls fail at runtime on newer macOS.

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
ANIMATIONS
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

- Arc gauge trim: .animation(.spring(response:0.6, dampingFraction:0.8))
- All Text numeric values: wrap in AnimatableNumber view that interpolates
  Double → String over 0.4s so numbers count up/down smoothly.
- Progress bars: animate .frame(width:) with .easeInOut(0.4).
- Sparkline: on each new data point, use withAnimation(.linear(0.0)) 
  to shift — the animation here is visual scrolling, not value lerp.
- Card hover: .onHover { hovering in withAnimation(.easeOut(0.15)) { 
    scale = hovering ? 1.015 : 1.0 
    borderOpacity = hovering ? 0.18 : 0.08 }}
- Status dot pulse: scaleEffect animating 0.85 ↔ 1.15 with 
  .easeInOut(duration:1.2).repeatForever(autoreverses:true)

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
OUTPUT REQUIREMENTS
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

- Output every file completely. Zero placeholder comments ("// TODO").
- All metrics must be REAL system data — no random/mock values.
- All SMC keys used must be Intel x86 keys only.
- App must compile on macOS 12+ targeting x86_64 architecture only.
  Set ARCHS = x86_64 in build settings. Do NOT include arm64 slice.
- Generate a README.md with:
    1. How to open in Xcode and disable App Sandbox
    2. Why SMC access requires sandbox off
    3. How to code-sign for local use (ad-hoc signing)
    4. Known limitations (SMART data requires physical disk, 
       not Fusion Drive or external)