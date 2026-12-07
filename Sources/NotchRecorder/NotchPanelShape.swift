import SwiftUI

// Concave upper corners flow out into the screen edge; the lower corners
// curve inward like the bottom of the physical notch.
struct NotchPanelShape: Shape {
    var bottomLeadingRadius: CGFloat = 28
    var bottomTrailingRadius: CGFloat = 28

    func path(in rect: CGRect) -> Path {
        let top = min(12, rect.width / 4, rect.height / 4)
        let bottomLeft = min(bottomLeadingRadius, (rect.width - 2 * top) / 2, rect.height / 2)
        let bottomRight = min(bottomTrailingRadius, (rect.width - 2 * top) / 2, rect.height / 2)
        let left = rect.minX + top
        let right = rect.maxX - top
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: left, y: rect.minY + top),
            control: CGPoint(x: left, y: rect.minY)
        )
        path.addLine(to: CGPoint(x: left, y: rect.maxY - bottomLeft))
        path.addQuadCurve(
            to: CGPoint(x: left + bottomLeft, y: rect.maxY),
            control: CGPoint(x: left, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: right - bottomRight, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: right, y: rect.maxY - bottomRight),
            control: CGPoint(x: right, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: right, y: rect.minY + top))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: right, y: rect.minY)
        )
        path.closeSubpath()
        return path
    }
}

