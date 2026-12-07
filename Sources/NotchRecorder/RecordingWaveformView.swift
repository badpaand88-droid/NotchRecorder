import SwiftUI

struct RecordingWaveformView: View {
    let recording: RecordingStore
    var strokeMultiplier: CGFloat = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let green = Color(red: 0.298, green: 0.961, blue: 0.604)

    private struct Layer {
        let delay: Double
        let sampleOffset: Int
        let amplitude: CGFloat
        let width: CGFloat
        let opacity: Double
    }

    private static let layers = [
        Layer(delay: 0.23, sampleOffset: 7, amplitude: 0.29, width: 0.60, opacity: 0.35),
        Layer(delay: 0.115, sampleOffset: 3, amplitude: 0.34, width: 0.80, opacity: 0.60),
        Layer(delay: 0, sampleOffset: 0, amplitude: 0.39, width: 1.20, opacity: 1)
    ]

    var body: some View {
        Canvas { context, size in
            let levels = recording.levels
            guard !levels.isEmpty else { return }
            var time = recording.elapsed
            #if DEBUG
            if recording.isPreview { time = 0.64 }
            #endif
            if reduceMotion { time = 0.64 }

            let gradient = Gradient(stops: [
                .init(color: Self.green.opacity(0.18), location: 0),
                .init(color: Self.green.opacity(0.69), location: 0.27),
                .init(color: Self.green, location: 0.5),
                .init(color: Self.green.opacity(0.69), location: 0.73),
                .init(color: Self.green.opacity(0.18), location: 1)
            ])

            // Three copies share the same centre line. The faint copies trail
            // the measured input instead of forming separate rows of waves.
            for layer in Self.layers {
                let index = max(0, levels.count - 1 - layer.sampleOffset)
                let energy = min(1, max(0, sqrt(levels[index]) - 0.14) * 1.8)
                let phase = time - layer.delay
                var path = Path()
                for step in 0...180 {
                    let fraction = CGFloat(step) / 180
                    let centre = fraction - 0.5
                    let envelope = exp(-pow(centre / 0.18, 2)) * pow(sin(fraction * .pi), 2)
                    let carrier = sin(centre * 38 - phase * 7)
                        * (0.7 + 0.3 * cos(centre * 15 + phase * 2))
                    let point = CGPoint(
                        x: fraction * size.width,
                        y: size.height / 2 + energy * size.height * layer.amplitude * envelope * carrier
                    )
                    if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
                var drawing = context
                drawing.opacity = layer.opacity
                drawing.addFilter(.shadow(color: Self.green.opacity(0.35), radius: layer.delay == 0 ? 1.2 : 0.4))
                drawing.stroke(path, with: .linearGradient(
                    gradient, startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)
                ), style: StrokeStyle(lineWidth: layer.width * strokeMultiplier, lineCap: .round, lineJoin: .round))
            }
        }
        .accessibilityHidden(true)
    }
}
