import AppKit

@MainActor
final class RecordingFolder {
    private var isChoosing = false
    private let bookmarkKey = "recordingsFolderBookmark"

    var url: URL? {
        guard let bookmark = UserDefaults.standard.data(forKey: bookmarkKey) else { return nil }
        var stale = false
        guard let folder = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting],
                                    relativeTo: nil, bookmarkDataIsStale: &stale),
              (try? folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { return nil }
        if stale { try? save(folder) }
        return folder
    }

    func choose() throws -> Bool {
        guard !isChoosing else { return false }
        isChoosing = true
        defer { isChoosing = false }
        let panel = NSOpenPanel()
        panel.title = "Папка для записей"
        panel.message = "Выберите папку, в которую NotchRecorder будет сохранять аудио."
        panel.prompt = "Выбрать"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = url ?? FileManager.default.urls(for: .musicDirectory, in: .userDomainMask).first
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let folder = panel.url else { return false }
        guard FileManager.default.isWritableFile(atPath: folder.path) else {
            throw CocoaError(.fileWriteNoPermission)
        }
        try save(folder)
        return true
    }

    private func save(_ folder: URL) throws {
        let bookmark = try folder.bookmarkData()
        UserDefaults.standard.set(bookmark, forKey: bookmarkKey)
    }
}
