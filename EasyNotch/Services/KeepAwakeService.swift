import Foundation
import IOKit.pwr_mgt
import Combine

/// Keeps the Mac (and optionally the display) awake, like Caffeine or Amphetamine.
final class KeepAwakeService: ObservableObject {
    @Published private(set) var isActive = false
    @Published private(set) var until: Date?
    @Published var keepDisplayOn = true {
        didSet { if isActive { activate(minutes: remainingMinutes) } }
    }

    private var assertion: IOPMAssertionID = 0
    private var endWork: DispatchWorkItem?

    private var remainingMinutes: Double? {
        until.map { max(1, $0.timeIntervalSinceNow / 60) }
    }

    /// `nil` minutes = until turned off.
    func activate(minutes: Double?) {
        release()
        let type = (keepDisplayOn ? kIOPMAssertionTypePreventUserIdleDisplaySleep
                                  : kIOPMAssertionTypePreventUserIdleSystemSleep) as CFString
        let result = IOPMAssertionCreateWithName(type, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                 "EasyNotch keeps the Mac awake" as CFString, &assertion)
        guard result == kIOReturnSuccess else { return }
        isActive = true

        if let minutes {
            until = Date().addingTimeInterval(minutes * 60)
            let work = DispatchWorkItem { [weak self] in self?.deactivate() }
            endWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + minutes * 60, execute: work)
        } else {
            until = nil
        }
    }

    func deactivate() {
        release()
        isActive = false
        until = nil
    }

    private func release() {
        endWork?.cancel()
        endWork = nil
        if assertion != 0 {
            IOPMAssertionRelease(assertion)
            assertion = 0
        }
    }
}
