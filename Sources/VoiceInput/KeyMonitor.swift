import Cocoa

final class KeyMonitor {
    var onTriggerDown: (() -> Void)?
    var onTriggerUp: (() -> Void)?

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var triggerActive = false

    /// Right Option's device-specific modifier bit (NX_DEVICERALTKEYMASK from
    /// IOKit's IOLLEvent.h). CGEventFlags only exposes a combined `.maskAlternate`,
    /// so this raw low bit is what distinguishes the right Option key from the
    /// left — letting the left Option key keep working as a normal modifier.
    private static let rightOptionMask: UInt64 = 0x40

    /// Start monitoring. Returns false if accessibility permission is missing.
    func start() -> Bool {
        let mask = CGEventMask(1 << CGEventType.flagsChanged.rawValue)
        let refcon = Unmanaged.passUnretained(self).toOpaque()

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon -> Unmanaged<CGEvent>? in
                guard let refcon else { return Unmanaged.passRetained(event) }
                let monitor = Unmanaged<KeyMonitor>.fromOpaque(refcon).takeUnretainedValue()
                return monitor.handle(type: type, event: event)
            },
            userInfo: refcon
        ) else {
            return false
        }

        eventTap = tap
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    func stop() {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        runLoopSource = nil
        eventTap = nil
    }

    // MARK: - Private

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // Re-enable tap if the system disabled it
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passRetained(event)
        }

        let rightOptionDown = (event.flags.rawValue & KeyMonitor.rightOptionMask) != 0

        if rightOptionDown && !triggerActive {
            triggerActive = true
            DispatchQueue.main.async { [weak self] in self?.onTriggerDown?() }
            return nil // suppress Right Option press so it never acts as a normal modifier
        } else if !rightOptionDown && triggerActive {
            triggerActive = false
            DispatchQueue.main.async { [weak self] in self?.onTriggerUp?() }
            return nil // suppress Right Option release
        }

        return Unmanaged.passRetained(event)
    }
}
