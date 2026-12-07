import AppKit
import Observation
import SwiftUI

@MainActor
final class RecordingPanel {
    private let recording: RecordingStore
    private let panel: NSPanel
    private let hostingView: NSHostingView<RecordingIslandView>
    private var isVisible = false
    private var transition = UUID()

    init(recording: RecordingStore) {
        self.recording = recording
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        hostingView = NSHostingView(rootView: RecordingIslandView(recording: recording, notchWidth: 184))
        hostingView.sizingOptions = []
        panel.contentView = hostingView
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        observeRecording()
    }

    private func observeRecording() {
        withObservationTracking {
            update()
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeRecording() }
        }
    }

    func update() {
        let show = recording.showsIsland
        guard show || isVisible else { return }
        guard let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main else {
            panel.orderOut(nil)
            isVisible = false
            transition = UUID()
            return
        }

        let notch = notchRect(on: screen)
        let expanded = RecordingIslandLayout.frame(notch: notch, screen: screen.frame)
        hostingView.rootView = RecordingIslandView(recording: recording, notchWidth: notch.width)
        guard show != isVisible else {
            panel.setFrame(expanded, display: true)
            return
        }

        isVisible = show
        let currentTransition = UUID()
        transition = currentTransition
        if show {
            if !panel.isVisible { panel.setFrame(notch, display: true) }
            panel.orderFrontRegardless()
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.28
            panel.animator().setFrame(show ? expanded : notch, display: true)
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.transition == currentTransition, !show else { return }
                self.panel.orderOut(nil)
            }
        })
    }

    private func notchRect(on screen: NSScreen) -> NSRect {
        let height = max(screen.safeAreaInsets.top, 24)
        let y = screen.frame.maxY - height
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea,
           right.minX > left.maxX {
            return NSRect(x: left.maxX, y: y, width: right.minX - left.maxX, height: height)
        }
        let width: CGFloat = 184
        return NSRect(x: screen.frame.midX - width / 2, y: y, width: width, height: height)
    }
}
