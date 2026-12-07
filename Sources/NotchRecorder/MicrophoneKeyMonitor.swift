import AppKit
import IOKit.hid
import Observation
import OSLog

/// Observes only the Dictation/F5 HID elements; never grabs the keyboard.
@MainActor @Observable
final class MicrophoneKeyMonitor {
    @ObservationIgnored private var manager: IOHIDManager?
    @ObservationIgnored private var detector = DoublePressDetector()
    @ObservationIgnored private let action: () -> Void
    @ObservationIgnored private var eventTap: MicrophoneEventTap?
    @ObservationIgnored private var lastPressAt: TimeInterval = -.infinity
    @ObservationIgnored private let logger = Logger(subsystem: "app.notchpulse.NotchRecorder", category: "RecordingKey")
    private(set) var isRunning = false
    private(set) var status = "Проверяем доступ к клавише…"
    private(set) var pressCount = 0
    private(set) var lastMediaKey: Int?

    init(action: @escaping () -> Void) { self.action = action }

    func start(requestPermission: Bool = false) {
        if eventTap == nil {
            eventTap = MicrophoneEventTap(onPress: { [weak self] in
                self?.receivePress(source: "event-tap")
            }, onMediaEvent: { [weak self] key in
                self?.lastMediaKey = key
                self?.logger.debug("Media event type: \(key)")
            })
        }
        if requestPermission { _ = CGRequestListenEventAccess() }
        eventTap?.start()
        guard manager == nil else { return }
        let access = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent)
        guard access == kIOHIDAccessTypeGranted else {
            updateStatus(eventTap?.isRunning == true ? "Клавиша F5 готова" : "Нет доступа к клавише (\(access.rawValue))")
            return
        }
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatchingMultiple(manager, [
            [kIOHIDDeviceUsagePageKey: 0x01, kIOHIDDeviceUsageKey: 0x06],
            [kIOHIDDeviceUsagePageKey: 0x0c, kIOHIDDeviceUsageKey: 0x01]
        ] as CFArray)
        IOHIDManagerSetInputValueMatchingMultiple(manager, [
            [kIOHIDElementUsagePageKey: 0x0c, kIOHIDElementUsageKey: 0xcf],
            [kIOHIDElementUsagePageKey: 0x07, kIOHIDElementUsageKey: 0x3e]
        ] as CFArray)
        IOHIDManagerRegisterInputValueCallback(manager, { context, _, _, value in
            guard let context else { return }
            MainActor.assumeIsolated {
                let monitor = Unmanaged<MicrophoneKeyMonitor>.fromOpaque(context).takeUnretainedValue()
                let element = IOHIDValueGetElement(value)
                let page = IOHIDElementGetUsagePage(element)
                let usage = IOHIDElementGetUsage(element)
                guard (page == 0x0c && usage == 0xcf) || (page == 0x07 && usage == 0x3e) else { return }
                if IOHIDValueGetIntegerValue(value) != 0 {
                    monitor.receivePress(source: "HID")
                }
            }
        }, Unmanaged.passUnretained(self).toOpaque())
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        let result = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        guard result == kIOReturnSuccess else {
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            updateStatus(eventTap?.isRunning == true ? "Клавиша F5 готова" : "Клавиатура недоступна (\(result))")
            return
        }
        self.manager = manager
        updateStatus("Клавиша 🎤 / F5 готова")
    }

    private func updateStatus(_ text: String) {
        isRunning = manager != nil || eventTap?.isRunning == true
        if status != text {
            status = text
            logger.notice("Keyboard monitor: \(text, privacy: .public)")
        }
    }

    private func receivePress(source: String) {
        let now = ProcessInfo.processInfo.systemUptime
        // The same press can arrive through both observation APIs.
        guard now - lastPressAt >= 0.06 else { return }
        lastPressAt = now
        pressCount += 1
        logger.notice("Microphone key press via \(source, privacy: .public), count \(self.pressCount)")
        if detector.receiveTap(at: now) {
            logger.notice("Double microphone press: toggle recording")
            action()
        }
    }

    func stop() {
        eventTap?.stop()
        guard let manager else { return }
        IOHIDManagerRegisterInputValueCallback(manager, nil, nil)
        IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        self.manager = nil
        isRunning = false
        detector = DoublePressDetector()
    }
}
