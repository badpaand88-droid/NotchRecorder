import XCTest
@testable import NotchRecorder
import AVFoundation

final class MixedAudioTests: XCTestCase {
    // Use real HAL-shaped input buffers, then decode the final AAC file and
    // measure each source independently, including the right system channel.
    func testMicAndStereoSystem() throws { try verify(mic: true, system: true, rate: 48000) }
    func testQuietMac() throws { try verify(mic: true, system: false, rate: 44100) }
    func testQuietMic() throws { try verify(mic: false, system: true, rate: 48000) }

    private func verify(mic: Bool, system: Bool, rate: Double) throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = try MixedAudioWriter(url: url, sampleRate: rate, micChannels: 1)
        let list = AudioBufferList.allocate(maximumBuffers: 2)
        defer { free(list.unsafeMutablePointer) }
        let n = 512
        var voice = [Float](repeating: 0, count: n)
        var stereo = [Float](repeating: 0, count: n * 2)
        for block in 0..<90 {
            for i in 0..<n {
                let t = 2 * Double.pi * Double(block * n + i) / rate
                voice[i] = mic ? Float(sin(440 * t)) * 0.6 : 0
                stereo[2 * i] = system ? Float(sin(770 * t)) * 0.6 : 0
                stereo[2 * i + 1] = system ? Float(sin(990 * t)) * 0.6 : 0
            }
            voice.withUnsafeMutableBytes { first in
                stereo.withUnsafeMutableBytes { second in
                    list[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(first.count), mData: first.baseAddress)
                    list[1] = AudioBuffer(mNumberChannels: 2, mDataByteSize: UInt32(second.count), mData: second.baseAddress)
                    writer.consume(list.unsafePointer)
                }
            }
            if block % 8 == 0 { Thread.sleep(forTimeInterval: 0.01) }
        }
        let status = writer.finish()
        XCTAssertEqual(status.error, noErr)
        XCTAssertEqual(status.frames, Int64(n * 90))
        XCTAssertEqual(status.heardSystem, system)
        XCTAssertGreaterThan(status.power, 0)
        let file = try AVAudioFile(forReading: url)
        XCTAssertEqual(file.processingFormat.channelCount, 1)
        XCTAssertEqual(file.processingFormat.sampleRate, 44100)
        XCTAssertEqual(Double(file.length) / 44100, Double(n * 90) / rate, accuracy: 0.06)
        let pcm = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 30000))
        try file.read(into: pcm)
        let samples = try XCTUnwrap(pcm.floatChannelData?[0])
        guard pcm.frameLength >= 26460 else { return XCTFail("Truncated recording") }
        for (freq, expected) in [(440.0, mic), (770.0, system), (990.0, system)] {
            var a = 0.0, b = 0.0
            for i in 4410..<26460 {
                let t = 2 * Double.pi * Double(i) * freq / 44100
                a += Double(samples[i]) * cos(t)
                b += Double(samples[i]) * sin(t)
            }
            XCTAssertEqual(hypot(a, b) * 2 / 22050 > 0.07, expected, "Tone \(freq)")
        }
    }

    func testMissingInputDoesNotLeaveEmptyRecording() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
        let writer = try MixedAudioWriter(url: url, sampleRate: 48000, micChannels: 1)
        var input = AudioBufferList()
        writer.consume(&input)
        XCTAssertNotEqual(writer.meter.error, noErr)
        XCTAssertEqual(writer.finish().frames, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }
}
