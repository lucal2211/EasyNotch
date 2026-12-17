import Foundation
import IOKit.ps
import Combine

/// Battery level and charger state from IOKit power sources.
final class PowerService: ObservableObject {
    @Published private(set) var level = 100
    @Published private(set) var isCharging = false
    @Published private(set) var isOnAC = false
    @Published private(set) var hasBattery = false
    /// Minutes until full while charging, until empty on battery; nil while macOS is still estimating.
    @Published private(set) var minutesRemaining: Int?

    /// "1:20 until full" / "3:05 left"
    var remainingText: String? {
        guard let minutes = minutesRemaining, minutes > 0, minutes < 24 * 60 else { return nil }
        let time = String(format: "%d:%02d", minutes / 60, minutes % 60)
        if isOnAC { return isCharging ? LF("%@ until full", time) : nil }
        return LF("%@ left", time)
    }

    /// Called when a charger is plugged in or removed.
    var onPowerSourceChange: ((Int, Bool) -> Void)?
    /// Called once when the battery drops to 20 % and to 10 % on battery power.
    var onLowBattery: ((Int) -> Void)?
    private var warnedLevels: Set<Int> = []

    private var runLoopSource: CFRunLoopSource?

    func start() {
        update(notify: false)
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let service = Unmanaged<PowerService>.fromOpaque(context).takeUnretainedValue()
            service.update(notify: true)
        }, context)?.takeRetainedValue() else { return }
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
    }

    private func update(notify: Bool) {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return }

        for source in sources {
            guard let info = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  info["Type"] as? String == "InternalBattery" else { continue }

            let current = info["Current Capacity"] as? Int ?? 0
            let max = info["Max Capacity"] as? Int ?? 100
            let newLevel = max > 0 ? Int((Double(current) / Double(max) * 100).rounded()) : current
            let newOnAC = info["Power Source State"] as? String == "AC Power"
            let newCharging = info["Is Charging"] as? Bool ?? false

            let remaining = newOnAC ? info["Time to Full Charge"] as? Int : info["Time to Empty"] as? Int
            let newRemaining = (remaining ?? -1) > 0 ? remaining : nil
            if newRemaining != minutesRemaining { minutesRemaining = newRemaining }

            let changed = newOnAC != isOnAC
            hasBattery = true
            level = newLevel
            isCharging = newCharging
            isOnAC = newOnAC

            if notify && changed {
                onPowerSourceChange?(newLevel, newOnAC)
            }
            if newOnAC {
                warnedLevels.removeAll()
            } else if notify {
                for threshold in [20, 10] where newLevel <= threshold && !warnedLevels.contains(threshold) {
                    warnedLevels.formUnion([20, 10].filter { $0 >= threshold })
                    onLowBattery?(newLevel)
                    break
                }
            }
            return
        }
    }
}
