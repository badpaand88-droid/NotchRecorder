import AppKit

/// Passive event observation: never consumes or synthesizes keystrokes.
@MainActor
final class MicrophoneEventTap {
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private let onPress: () -> Void
    private let onMediaEvent: (Int) -> Void
    var isRunning: Bool { tap != nil }

    init(onPress: @escaping () -> Void, onMediaEvent: @escaping (Int) -> Void) {
        self.onPress = onPress
        self.onMediaEvent = onMediaEvent
    }

    func start() {
        guard tap == nil, CGPreflightListenEventAccess() else { return }
        let mask = (CGEventMask(1) << CGEventType.keyDown.rawValue) | (CGEventMask(1) << 14)
        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap, place: .headInsertEventTap, options: .listenOnly,
            eventsOfInterest: mask,
            callback: { _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                MainActor.assumeIsolated {
                    let monitor = Unmanaged<MicrophoneEventTap>.fromOpaque(context).takeUnretainedValue()
                    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                        if let tap = monitor.tap { CGEvent.tapEnable(tap: tap, enable: true) }
                    } else if type == .keyDown {
                        // F5 before the system transforms it into Dictation.
                        if event.getIntegerValueField(.keyboardEventKeycode) == 96,
                           event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
                            monitor.onPress()
                        }
                    } else if type.rawValue == 14, let native = NSEvent(cgEvent: event),
                              native.subtype.rawValue == 8 {
                        let data = native.data1
                        if ((data >> 8) & 0xff) == 0x0a { monitor.onMediaEvent((data >> 16) & 0xffff) }
                    }
                }
                return Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        self.tap = tap
        self.source = source
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        source = nil
        tap = nil
    }
}
