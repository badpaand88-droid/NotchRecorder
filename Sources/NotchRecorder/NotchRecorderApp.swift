import AppKit
import OSLog
import ServiceManagement

@main @MainActor
final class NotchRecorderApp: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let recording = RecordingStore()
    private let folder = RecordingFolder()
    private let loginService = SMAppService.mainApp
    private let loginConfiguredKey = "loginItemConfigured"
    private let logger = Logger(subsystem: "app.notchpulse.NotchRecorder", category: "Startup")
    private lazy var keyMonitor = MicrophoneKeyMonitor { [weak self] in self?.toggleRecording() }
    private var panel: RecordingPanel?
    private var statusItem: NSStatusItem?
    private var permissionTimer: Timer?

    static func main() {
        let app = NSApplication.shared
        let delegate = NotchRecorderApp()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel = RecordingPanel(recording: recording)
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let image = Bundle.main.image(forResource: "StatusWave")
            ?? NSImage(systemSymbolName: "waveform.path", accessibilityDescription: nil)
        image?.size = NSSize(width: 22, height: 17)
        image?.isTemplate = true
        item.button?.image = image
        item.button?.setAccessibilityLabel("NotchRecorder")
        item.button?.toolTip = "NotchRecorder — микрофон и звук Mac"
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item

        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--recording-preview") {
            recording.showPreview()
            return
        }
        #endif

        keyMonitor.start()
        recording.transcriptions.resume()
        let timer = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.keyMonitor.start() }
        }
        RunLoop.main.add(timer, forMode: .common)
        permissionTimer = timer

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.folder.url == nil { self.chooseFolder() }
            else { self.enableLoginOnFirstSetup() }
        }
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        panel?.update()
    }

    func applicationWillTerminate(_ notification: Notification) {
        permissionTimer?.invalidate()
        keyMonitor.stop()
        recording.shutdown()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let sources = menu.addItem(withTitle: "Микрофон + звук Mac", action: nil, keyEquivalent: "")
        sources.isEnabled = false
        if recording.isRecording && !recording.heardSystem {
            let item = menu.addItem(withTitle: "Пока нет сигнала от Mac", action: nil, keyEquivalent: "")
            item.toolTip = "Если на Mac играет звук, проверьте разрешение на запись системного звука."
            item.isEnabled = false
        }
        menu.addItem(.separator())
        if !keyMonitor.isRunning {
            addItem("Настроить клавишу 🎤 / F5…", action: #selector(configureKey), to: menu)
            menu.addItem(.separator())
        }
        addItem("Выбрать папку для записей…", action: #selector(chooseFolder), to: menu)
        if folder.url != nil {
            addItem("Открыть папку с записями", action: #selector(openFolder), to: menu)
        }
        if let status = recording.transcriptions.status {
            let item = menu.addItem(withTitle: status, action: nil, keyEquivalent: "")
            item.isEnabled = false
        }
        if recording.transcriptions.latestTranscript != nil {
            addItem("Открыть последнюю расшифровку", action: #selector(openTranscript), to: menu)
        }
        let login = addItem("Запускать при входе в macOS", action: #selector(toggleLogin), to: menu)
        login.state = loginService.status == .enabled ? .on : .off
        if loginService.status == .requiresApproval {
            addItem("Открыть объекты входа…", action: #selector(openLoginSettings), to: menu)
        }
        menu.addItem(.separator())
        addItem("Выйти из NotchRecorder", action: #selector(quit), to: menu)
    }

    @discardableResult
    private func addItem(_ title: String, action: Selector, to menu: NSMenu) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func chooseFolder() {
        let needsSetup = folder.url == nil
        do {
            guard try folder.choose() else { return }
            enableLoginOnFirstSetup()
            if needsSetup && !keyMonitor.isRunning { configureKey() }
        } catch {
            showAlert("Не удалось выбрать папку", message: error.localizedDescription)
        }
    }

    @objc private func openFolder() {
        guard let url = folder.url else { chooseFolder(); return }
        NSWorkspace.shared.open(url)
    }

    @objc private func openTranscript() {
        guard let url = recording.transcriptions.latestTranscript else { return }
        NSWorkspace.shared.open(url)
    }

    private func toggleRecording() {
        if recording.isRecording { recording.stop(); return }
        guard let url = folder.url else { chooseFolder(); return }
        recording.toggle(in: url)
    }

    @objc private func configureKey() {
        let alert = NSAlert()
        alert.messageText = "Двойное нажатие 🎤"
        alert.informativeText = "Включите NotchRecorder в разделе «Мониторинг ввода». Затем дважды нажмите 🎤 / F5, чтобы начать запись, и повторите, чтобы сохранить её. Каждая запись включает микрофон и звук Mac, в том числе уведомления. При первой записи разрешите доступ к обоим источникам."
        alert.addButton(withTitle: "Открыть настройки")
        alert.addButton(withTitle: "Позже")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        keyMonitor.start(requestPermission: true)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
    }

    private var installedInApplications: Bool {
        let parent = Bundle.main.bundleURL.deletingLastPathComponent().resolvingSymlinksInPath().path
        let applications = FileManager.default.urls(for: .applicationDirectory, in: [.localDomainMask, .userDomainMask])
        return applications.contains { $0.resolvingSymlinksInPath().path == parent }
    }

    private func enableLoginOnFirstSetup() {
        let defaults = UserDefaults.standard
        guard installedInApplications, !defaults.bool(forKey: loginConfiguredKey) else { return }
        do {
            if loginService.status == .notRegistered { try loginService.register() }
            guard loginService.status != .notFound else { return }
            defaults.set(true, forKey: loginConfiguredKey)
            logger.notice("Login item status: \(String(describing: self.loginService.status), privacy: .public)")
        } catch {
            logger.error("Login item registration failed: \(error.localizedDescription, privacy: .public)")
            showAlert("Автозапуск не включился", message: "Попробуйте включить его из меню NotchRecorder. \(error.localizedDescription)")
        }
    }

    @objc private func toggleLogin() {
        guard installedInApplications else {
            showAlert("Перенесите NotchRecorder в «Программы»", message: "Затем запустите установленную копию, чтобы включить автозапуск.")
            return
        }
        do {
            switch loginService.status {
            case .enabled: try loginService.unregister()
            case .requiresApproval: openLoginSettings()
            default: try loginService.register()
            }
            UserDefaults.standard.set(true, forKey: loginConfiguredKey)
        } catch {
            showAlert("Не удалось изменить автозапуск", message: error.localizedDescription)
        }
    }

    @objc private func openLoginSettings() { SMAppService.openSystemSettingsLoginItems() }
    @objc private func quit() { NSApp.terminate(nil) }

    private func showAlert(_ title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "Понятно")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
