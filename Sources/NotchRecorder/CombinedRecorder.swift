import AudioToolbox
import CoreAudio
import Foundation

// A private, temporary HAL device supplies both sources on a single clock.
// Never replace the user's default input/output or route playback through the app.
final class CombinedRecorder {
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var proc: AudioDeviceIOProcID?
    private(set) var writer: MixedAudioWriter?
    private let accessHint = "Проверьте доступ NotchRecorder к записи системного звука в разделе «Конфиденциальность и безопасность»."

    func start(url: URL) throws {
        do {
            let mic = try Self.defaultInput()
            let uid = try Self.deviceUID(mic)
            let channels = try Self.inputChannels(mic)
            guard channels > 0 else { throw CaptureError("Подключите микрофон и повторите запись.") }

            let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
            description.name = "NotchRecorder"
            description.isPrivate = true
            description.muteBehavior = .unmuted
            try CaptureError.check(AudioHardwareCreateProcessTap(description, &tap), accessHint)

            let config: [String: Any] = [
                kAudioAggregateDeviceNameKey: "NotchRecorder",
                kAudioAggregateDeviceUIDKey: UUID().uuidString,
                kAudioAggregateDeviceIsPrivateKey: true,
                kAudioAggregateDeviceIsStackedKey: false,
                kAudioAggregateDeviceMainSubDeviceKey: uid,
                kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: uid]],
                // Do not wait for playback to begin before recording the microphone.
                kAudioAggregateDeviceTapAutoStartKey: false,
                kAudioAggregateDeviceTapListKey: [[
                    kAudioSubTapUIDKey: description.uuid.uuidString,
                    kAudioSubTapDriftCompensationKey: true
                ] as [String: Any]]
            ]
            try CaptureError.check(AudioHardwareCreateAggregateDevice(config as CFDictionary, &device),
                                   "Не удалось объединить микрофон и звук Mac. " + accessHint)

            let rate = try Self.sampleRate(device)
            guard rate.isFinite, rate > 0 else { throw CaptureError("Недоступна частота аудиоустройства.") }
            let writer = try MixedAudioWriter(url: url, sampleRate: rate, micChannels: channels)
            self.writer = writer
            let status = AudioDeviceCreateIOProcIDWithBlock(&proc, device, nil) { _, input, _, _, _ in
                writer.consume(input)
            }
            try CaptureError.check(status, "Не удалось подключить аудиоустройство.")
            guard let proc else { throw CaptureError("Недоступен аудиовход.") }
            try CaptureError.check(AudioDeviceStart(device, proc), "Не удалось начать запись. " + accessHint)
        } catch {
            stop()
            throw error
        }
    }

    @discardableResult
    func stop() -> MixedAudioWriter.Meter? {
        if let proc {
            AudioDeviceStop(device, proc)
            AudioDeviceDestroyIOProcID(device, proc)
            self.proc = nil
        }
        if device != kAudioObjectUnknown {
            AudioHardwareDestroyAggregateDevice(device)
            device = kAudioObjectUnknown
        }
        if tap != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tap)
            tap = kAudioObjectUnknown
        }
        return writer?.finish()
    }

    deinit { stop() }

    private static func read(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector,
                             _ value: UnsafeMutableRawPointer, _ bytes: Int) throws {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(bytes)
        try CaptureError.check(AudioObjectGetPropertyData(device, &address, 0, nil, &size, value),
                               "Не удалось получить параметры аудиоустройства.")
    }

    private static func defaultInput() throws -> AudioObjectID {
        var input = AudioObjectID(kAudioObjectUnknown)
        try read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice,
                 &input, MemoryLayout<AudioObjectID>.size)
        guard input != kAudioObjectUnknown else { throw CaptureError("Микрофон не найден.") }
        return input
    }

    private static func deviceUID(_ id: AudioObjectID) throws -> String {
        var uid: Unmanaged<CFString>?
        try read(id, kAudioDevicePropertyDeviceUID, &uid, MemoryLayout<Unmanaged<CFString>?>.size)
        guard let uid else { throw CaptureError("Микрофон недоступен.") }
        return uid.takeRetainedValue() as String
    }

    private static func sampleRate(_ id: AudioObjectID) throws -> Double {
        var rate = 0.0
        try read(id, kAudioDevicePropertyNominalSampleRate, &rate, MemoryLayout<Double>.size)
        return rate
    }

    private static func inputChannels(_ id: AudioObjectID) throws -> Int {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: kAudioDevicePropertyScopeInput, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        let message = "Не удалось получить каналы микрофона."
        try CaptureError.check(AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size), message)
        guard size >= MemoryLayout<AudioBufferList>.size else { throw CaptureError(message) }
        let storage = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { storage.deallocate() }
        try CaptureError.check(AudioObjectGetPropertyData(id, &address, 0, nil, &size, storage), message)
        let list = UnsafeMutableAudioBufferListPointer(storage.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }
}
