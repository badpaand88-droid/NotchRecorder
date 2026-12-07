import Foundation

struct WhisperTranscriber: Sendable {
    let executable: URL
    let model: URL

    init(bundle: Bundle = .main) {
        executable = bundle.bundleURL.appendingPathComponent("Contents/Helpers/whisper-cli")
        model = bundle.bundleURL.appendingPathComponent("Contents/Resources/ggml-small-q5_1.bin")
    }

    init(executable: URL, model: URL) {
        self.executable = executable
        self.model = model
    }

    func transcribe(_ audio: URL) throws -> URL {
        let files = FileManager.default
        let destination = audio.deletingPathExtension().appendingPathExtension("txt")
        if files.fileExists(atPath: destination.path) { return destination }
        guard files.isExecutableFile(atPath: executable.path),
              files.isReadableFile(atPath: model.path) else {
            throw TranscriptionError.missingResources
        }

        let work = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: work, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: work) }

        let pcm = work.appendingPathComponent("audio.wav")
        try run(URL(fileURLWithPath: "/usr/bin/afconvert"), [
            "-f", "WAVE", "-d", "LEI16@16000", "-c", "1", audio.path, pcm.path
        ], stage: "Конвертация аудио")

        let output = work.appendingPathComponent("transcript")
        let threads = min(4, ProcessInfo.processInfo.activeProcessorCount)
        try run(executable, [
            "-m", model.path, "-f", pcm.path, "-l", "auto", "-t", String(threads),
            "-otxt", "-of", output.path, "-np"
        ], stage: "Whisper")
        let transcript = try String(contentsOf: output.appendingPathExtension("txt"), encoding: .utf8)
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        let staging = destination.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).txt")
        defer { try? files.removeItem(at: staging) }
        try Data((text.isEmpty ? "" : text + "\n").utf8).write(to: staging, options: .withoutOverwriting)
        do {
            try files.moveItem(at: staging, to: destination)
        } catch CocoaError.fileWriteFileExists {
            // A retry can finish after a previous attempt has already saved the transcript.
        }
        return destination
    }

    private func run(_ executable: URL, _ arguments: [String], stage: String) throws {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationReason == .exit, process.terminationStatus == 0 else {
            throw TranscriptionError.commandFailed(stage, process.terminationStatus)
        }
    }

    private enum TranscriptionError: LocalizedError {
        case missingResources
        case commandFailed(String, Int32)

        var errorDescription: String? {
            switch self {
            case .missingResources:
                "В сборке отсутствует Whisper или его модель."
            case .commandFailed(let stage, let status):
                "\(stage) завершилась с ошибкой (\(status))."
            }
        }
    }
}
