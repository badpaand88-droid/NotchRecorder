import AppKit
import SwiftUI

@main @MainActor
struct RenderIcons {
    static func main() throws {
        let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let iconset = output.appendingPathComponent("NotchRecorder.iconset")
        try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
        let recording = RecordingStore()
        recording.showPreview()

        let icon = RoundedRectangle(cornerRadius: 28)
            .fill(.black)
            .overlay {
                RecordingWaveformView(recording: recording, strokeMultiplier: 2)
                    .frame(width: 103, height: 49)
            }
            .padding(8)
            .frame(width: 128, height: 128)
        for size in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let suffix = scale == 1 ? "" : "@2x"
                let name = "icon_\(size)x\(size)\(suffix).png"
                try render(icon, scale: CGFloat(size * scale) / 128, to: iconset.appendingPathComponent(name))
            }
        }

        let menuWave = RecordingWaveformView(recording: recording, strokeMultiplier: 1.4)
            .frame(width: 22, height: 17)
        try render(menuWave, scale: 3, to: output.appendingPathComponent("StatusWave.png"))
    }

    private static func render<Content: View>(_ view: Content, scale: CGFloat, to url: URL) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        guard let image = renderer.cgImage,
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try png.write(to: url)
    }
}
