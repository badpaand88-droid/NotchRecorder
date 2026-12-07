import Foundation
import CoreGraphics

enum RecordingIslandLayout {
    static let extensionWidth: CGFloat = 190

    static func frame(notch: CGRect, screen: CGRect) -> CGRect {
        let width = min(extensionWidth, max(0, notch.minX - screen.minX))
        return CGRect(x: notch.minX - width, y: notch.minY,
                      width: notch.width + width, height: notch.height)
    }
}
