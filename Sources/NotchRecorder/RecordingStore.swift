import AppKit
import AVFoundation
import Observation

@MainActor @Observable
final class RecordingStore: NSObject, AVAudioRecorderDelegate {
    private(set) var isRecording = false
    private(set) var isRequesting = false
    let transcriptions = RecordingTranscriptions()
    private(set) var elapsed: TimeInterval = 0
    private(set) var levels = Array(repeating: CGFloat(0), count: 48)
    #if DEBUG
    var isPreview = false
    func showPreview() {
        isPreview = true
        levels = (0..<48).map { CGFloat(0.3 + 0.6 * abs(sin(Double($0) * 0.37))) }
    }
    #endif
    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var sleepObserver: NSObjectProtocol?

    var showsIsland: Bool {
        #if DEBUG
        if isPreview { return true }
        #endif
        return isRecording
    }

    override init() {
        super.init()
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.stop() } }
    }

    func toggle(in folder: URL) {
        guard !isRequesting else { return }
        if isRecording { stop(); return }
        isRequesting = true
        Task { @MainActor in
            let allowed = await AVCaptureDevice.requestAccess(for: .audio)
            isRequesting = false
            guard allowed else {
                reportError("Разреши NotchRecorder доступ к микрофону в Системных настройках → Конфиденциальность и безопасность → Микрофон.")
                return
            }
            start(in: folder)
        }
    }

    private func start(in folder: URL) {
        do {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd HH-mm-ss"
            let file = folder.appendingPathComponent("Запись \(formatter.string(from: Date())) \(UUID().uuidString).m4a")
            let recorder = try AVAudioRecorder(url: file, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
                AVEncoderBitRateKey: 128_000
            ])
            recorder.delegate = self
            recorder.isMeteringEnabled = true
            guard recorder.record() else {
                reportError("Не удалось начать запись. Проверь подключение микрофона.")
                return
            }
            self.recorder = recorder
            elapsed = 0
            levels = Array(repeating: 0, count: 48)
            isRecording = true
            let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateMeter() }
            }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        } catch { reportError("Не удалось начать запись: \(error.localizedDescription)") }
    }

    private func updateMeter() {
        guard let recorder, isRecording else { return }
        recorder.updateMeters()
        elapsed = recorder.currentTime
        // A real dB measurement, compressed into a useful visual range.
        let amplitude = CGFloat(pow(10, max(-60, recorder.averagePower(forChannel: 0)) / 35))
        levels.removeFirst()
        levels.append(min(1, max(0, amplitude)))
    }

    func stop() {
        guard let recorder else { return }
        timer?.invalidate()
        timer = nil
        isRecording = false
        recorder.stop()
        self.recorder = nil
    }

    func shutdown() {
        stop()
        if let sleepObserver { NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver) }
        sleepObserver = nil
    }

    nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        let url = recorder.url
        Task { @MainActor in
            if self.recorder?.url == url { stop() }
            if flag {
                transcriptions.enqueue(url)
            } else {
                reportError("Запись прервалась. Проверьте свободное место на диске.")
            }
        }
    }

    nonisolated func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) {
        let url = recorder.url
        let message = error?.localizedDescription ?? "Неизвестная ошибка аудио"
        Task { @MainActor in
            guard self.recorder?.url == url else { return }
            stop()
            reportError("Ошибка записи: \(message)")
        }
    }

    private func reportError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "Запись NotchRecorder"
        alert.informativeText = message
        alert.addButton(withTitle: "Понятно")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
