import AppKit
import AVFoundation
import Observation

@MainActor @Observable
final class RecordingStore {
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
    @ObservationIgnored private var recorder: CombinedRecorder?
    @ObservationIgnored private var lastProgress = Date()
    @ObservationIgnored private var request: Task<Void, Never>?

    var heardSystem: Bool { recorder?.writer?.meter.heardSystem ?? false }
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var sleepObserver: NSObjectProtocol?

    var showsIsland: Bool {
        #if DEBUG
        if isPreview { return true }
        #endif
        return isRecording
    }

    init() {
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.stop() } }
    }

    func toggle(in folder: URL) {
        guard !isRequesting else { return }
        if isRecording { stop(); return }
        isRequesting = true
        request = Task { @MainActor in
            let allowed = await AVCaptureDevice.requestAccess(for: .audio)
            guard !Task.isCancelled else { return }
            request = nil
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
            let recorder = CombinedRecorder()
            try recorder.start(url: file)
            lastProgress = Date()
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
        guard let writer = recorder?.writer, isRecording else { return }
        let meter = writer.meter
        if meter.error != noErr { stop(); return }
        let duration = Double(meter.frames) / writer.sampleRate
        if duration > elapsed {
            lastProgress = Date()
        } else if Date().timeIntervalSince(lastProgress) > 3 {
            stop()
            reportError("Аудиоданные перестали поступать. Проверьте микрофон и доступ к записи системного звука.")
            return
        }
        elapsed = duration
        levels.removeFirst()
        levels.append(min(1, CGFloat(pow(Double(meter.power), 10.0 / 35))))
    }

    func stop() {
        request?.cancel()
        request = nil
        isRequesting = false
        guard let recorder else { return }
        timer?.invalidate()
        timer = nil
        isRecording = false
        self.recorder = nil
        guard let meter = recorder.stop(), let writer = recorder.writer else { return }
        if meter.frames > 0 { transcriptions.enqueue(writer.url) }
        if meter.error == kAudioHardwareBadStreamError {
            reportError("Запись прервалась. Проверьте подключение микрофона и доступ NotchRecorder к записи системного звука.")
        } else if meter.error != noErr {
            reportError("Ошибка сохранения записи (\(meter.error)). Проверьте свободное место на диске.")
        }
    }

    func shutdown() {
        stop()
        if let sleepObserver { NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver) }
        sleepObserver = nil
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
