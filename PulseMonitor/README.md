# PulseMonitor

PulseMonitor is a native macOS Intel-only system dashboard (SwiftUI + Swift 5.9) that reads live CPU, GPU, RAM, Disk, Network, Battery, Fan, and SMART telemetry using Apple system frameworks.

## 1. Open In Xcode + Disable App Sandbox

1. Open `PulseMonitor` as a macOS App project in Xcode.
2. Select the app target.
3. Go to **Signing & Capabilities**.
4. Remove **App Sandbox** entirely.
5. Keep **Hardened Runtime** enabled.
6. If AppleSMC calls fail at runtime, enable **Disable Library Validation** under Hardened Runtime.
7. Set build architecture to Intel-only (`x86_64`) in Build Settings.

## 2. Why SMC Access Requires Sandbox Off

`AppleSMC` and low-level IORegistry paths used by `IOServiceOpen`, `IOConnectCallStructMethod`, and raw storage/accelerator property reads are blocked by App Sandbox restrictions. PulseMonitor needs unsandboxed execution to access Intel SMC keys (e.g. `TC0P`, `F0Ac`, `TG0P`) and hardware registries directly.

## 3. Local Code Signing (Ad-Hoc)

For local unsigned testing builds, use ad-hoc signing:

```bash
codesign --force --deep --sign - /path/to/PulseMonitor.app
```

Then run:

```bash
open /path/to/PulseMonitor.app
```

## 4. Known Limitations

- SMART telemetry availability depends on physical internal drives and exposed IORegistry data.
- Some NVMe/Fusion/external devices do not expose full SMART dictionaries to user space.
- GPU utilization and VRAM fields vary by driver generation (Intel/NVIDIA/AMD on Intel Macs).
- Battery telemetry is unavailable on desktop Macs without an internal battery.
