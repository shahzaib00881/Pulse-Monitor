import Foundation

final class FanMonitor {
    private let smcReader: SMCReader?

    init(smcReader: SMCReader?) {
        self.smcReader = smcReader
    }

    func update() -> [FanMetrics] {
        guard let smcReader else {
            return []
        }

        let count = Int(smcReader.readUInt8("FNum"))
        guard count > 0 else {
            return []
        }

        return (0 ..< count).map { index in
            let actual = smcReader.readFPE2(key(for: index, suffix: "Ac"))
            let minimum = smcReader.readFPE2(key(for: index, suffix: "Mn"))
            let maximum = smcReader.readFPE2(key(for: index, suffix: "Mx"))
            let target = smcReader.readFPE2(key(for: index, suffix: "Tg"))
            let safe = smcReader.readFPE2(key(for: index, suffix: "Sf"))

            let percent = maximum > 0 ? (actual / maximum) * 100.0 : 0

            return FanMetrics(
                id: index,
                label: fanLabel(for: index),
                actualRPM: actual,
                minRPM: minimum,
                maxRPM: maximum,
                targetRPM: target,
                safeRPM: safe,
                percentOfMax: max(0, min(percent, 100))
            )
        }
    }

    private func key(for index: Int, suffix: String) -> String {
        "F\(index)\(suffix)"
    }

    private func fanLabel(for index: Int) -> String {
        switch index {
        case 0:
            return "CPU Fan"
        case 1:
            return "GPU Fan"
        default:
            return "Fan \(index + 1)"
        }
    }
}
