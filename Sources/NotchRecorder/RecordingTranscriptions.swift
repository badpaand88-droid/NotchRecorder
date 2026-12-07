import Foundation
import Observation

@MainActor @Observable
final class RecordingTranscriptions {
    private static let pendingKey = "pendingRecordingTranscriptions"

    private(set) var status: String?
    private(set) var latestTranscript: URL?
    @ObservationIgnored private let transcriber = WhisperTranscriber()
    @ObservationIgnored private var work: [URL] = []
    @ObservationIgnored private var pending: [String] = UserDefaults.standard.stringArray(forKey: pendingKey) ?? []
    @ObservationIgnored private var processing = false

    func resume() {
        let files = FileManager.default
        pending.removeAll { !files.fileExists(atPath: $0) }
        savePending()
        work = pending.map { URL(fileURLWithPath: $0) }
        processNext()
    }

    func enqueue(_ recording: URL) {
        guard !pending.contains(recording.path) else { return }
        pending.append(recording.path)
        savePending()
        work.append(recording)
        processNext()
    }

    private func processNext() {
        guard !processing, !work.isEmpty else { return }
        processing = true
        let audio = work.removeFirst()
        status = "Whisper расшифровывает запись…"
        let transcriber = self.transcriber

        Task { [weak self] in
            let result = await Task.detached(priority: .utility) {
                Result { try transcriber.transcribe(audio) }
            }.value
            guard let self else { return }
            processing = false
            switch result {
            case .success(let transcript):
                latestTranscript = transcript
                pending.removeAll { $0 == audio.path }
                savePending()
                status = "Расшифровка сохранена"
            case .failure(let error):
                status = "Не удалось расшифровать запись. \(error.localizedDescription)"
            }
            processNext()
        }
    }

    private func savePending() {
        UserDefaults.standard.set(pending, forKey: Self.pendingKey)
    }
}
