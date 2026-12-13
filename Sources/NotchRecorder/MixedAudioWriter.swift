import AudioToolbox
import Foundation
import os

struct CaptureError: LocalizedError {
    let errorDescription: String?

    init(_ message: String) { errorDescription = message }

    static func check(_ status: OSStatus, _ message: String) throws {
        if status != noErr { throw CaptureError("\(message) (Core Audio \(status))") }
    }
}

// One producer (the device IO block). Finish only after the device has stopped.
final class MixedAudioWriter {
    struct Meter {
        var frames: Int64 = 0
        var power: Float = 0
        var heardSystem = false
        var error: OSStatus = noErr
    }

    private let published = OSAllocatedUnfairLock(initialState: Meter())
    private var current = Meter()
    private var file: ExtAudioFileRef?
    private let samples = UnsafeMutableBufferPointer<Float>.allocate(capacity: 16384)
    private let micChannels: Int
    let sampleRate: Double
    let url: URL

    var meter: Meter { published.withLock { $0 } }

    init(url: URL, sampleRate: Double, micChannels: Int) throws {
        self.url = url
        self.sampleRate = sampleRate
        self.micChannels = micChannels

        var output = AudioStreamBasicDescription()
        output.mFormatID = kAudioFormatMPEG4AAC
        output.mSampleRate = 44100
        output.mChannelsPerFrame = 1
        var size = UInt32(MemoryLayout.size(ofValue: output))
        try CaptureError.check(AudioFormatGetProperty(kAudioFormatProperty_FormatInfo, 0, nil, &size, &output),
                               "Не удалось настроить AAC.")
        try CaptureError.check(ExtAudioFileCreateWithURL(url as CFURL, kAudioFileM4AType, &output, nil, 0, &file),
                               "Не удалось создать файл записи.")
        guard let file else { throw CaptureError("Не удалось открыть файл записи.") }
        do {
            var pcm = AudioStreamBasicDescription(mSampleRate: sampleRate, mFormatID: kAudioFormatLinearPCM,
                mFormatFlags: kAudioFormatFlagsNativeFloatPacked, mBytesPerPacket: 4, mFramesPerPacket: 1,
                mBytesPerFrame: 4, mChannelsPerFrame: 1, mBitsPerChannel: 32, mReserved: 0)
            try CaptureError.check(ExtAudioFileSetProperty(file, kExtAudioFileProperty_ClientDataFormat,
                UInt32(MemoryLayout.size(ofValue: pcm)), &pcm), "Не удалось настроить аудиоформат.")
            var converter: AudioConverterRef?
            size = UInt32(MemoryLayout.size(ofValue: converter))
            try CaptureError.check(ExtAudioFileGetProperty(file, kExtAudioFileProperty_AudioConverter, &size, &converter),
                                   "Не удалось получить кодировщик.")
            if let converter {
                var bitrate: UInt32 = 128000
                try CaptureError.check(AudioConverterSetProperty(converter, kAudioConverterEncodeBitRate, 4, &bitrate),
                                       "Не удалось настроить битрейт.")
            }
            // Allocate the async codec buffers before entering the real-time thread.
            try CaptureError.check(ExtAudioFileWriteAsync(file, 0, nil), "Не удалось подготовить запись.")
        } catch {
            _ = finish()
            throw error
        }
    }

    deinit {
        _ = finish()
        samples.deallocate()
    }

    func finish() -> Meter {
        if let file {
            self.file = nil
            let status = ExtAudioFileDispose(file)
            if status != noErr { current.error = status }
            if current.frames == 0 { try? FileManager.default.removeItem(at: url) }
        }
        return current
    }

    func consume(_ input: UnsafePointer<AudioBufferList>) {
        guard let file, current.error == noErr else { return }
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        let frames = mix(buffers)
        if frames > 0 {
            var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(
                mNumberChannels: 1, mDataByteSize: UInt32(frames * 4), mData: samples.baseAddress))
            current.error = ExtAudioFileWriteAsync(file, UInt32(frames), &list)
            if current.error == noErr { current.frames += Int64(frames) }
        } else {
            current.error = kAudioHardwareBadStreamError
        }
        _ = published.withLockIfAvailable { $0 = current }
    }

    // The aggregate exposes the microphone channels followed by a stereo process tap.
    // HAL can deliver interleaved streams or one buffer per channel.
    private func mix(_ buffers: UnsafeMutableAudioBufferListPointer) -> Int {
        var frames = 0
        var channel = 0
        for buffer in buffers {
            let count = Int(buffer.mNumberChannels)
            guard count > 0, let data = buffer.mData else { return 0 }
            let length = Int(buffer.mDataByteSize) / (count * 4)
            if channel == 0 {
                guard length > 0, length <= samples.count else { return 0 }
                frames = length
                samples.baseAddress!.update(repeating: 0, count: length)
            }
            guard length == frames else { return 0 }
            let source = data.assumingMemoryBound(to: Float.self)
            for offset in 0..<count {
                let system = channel >= micChannels
                let gain: Float = system ? 0.25 : 0.5 / Float(micChannels)
                var peak: Float = 0
                for i in 0..<frames {
                    let value = source[i * count + offset]
                    samples[i] += value * gain
                    peak = max(peak, abs(value))
                }
                if system && peak > 0.0001 { current.heardSystem = true }
                channel += 1
            }
        }
        guard channel == micChannels + 2 else { return 0 }
        var sum: Float = 0
        for i in 0..<frames {
            samples[i] = max(-1, min(1, samples[i]))
            sum += samples[i] * samples[i]
        }
        current.power = sum / Float(frames)
        return frames
    }
}
