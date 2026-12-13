import SwiftUI

struct RecordingIslandView: View {
    let recording: RecordingStore
    let notchWidth: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 9) {
                Button { recording.stop() } label: {
                    RoundedRectangle(cornerRadius: 2).fill(.red).frame(width: 8, height: 8)
                        .frame(width: 18, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Остановить и сохранить запись")
                .accessibilityLabel("Остановить запись")
                RecordingWaveformView(recording: recording).frame(width: 82, height: 22)
                Text(timeLabel)
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.8))
                    .monospacedDigit()
                    .accessibilityLabel("Длительность записи \(timeLabel)")
            }
            .padding(.leading, 17)
            .padding(.trailing, 10)
            .frame(width: RecordingIslandLayout.extensionWidth)
            Color.clear.frame(width: notchWidth)
        }
        .frame(maxHeight: .infinity)
        .background(.black)
        .clipShape(NotchPanelShape(bottomLeadingRadius: 15, bottomTrailingRadius: 12))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Идёт запись микрофона и звука Mac")
    }

    private var timeLabel: String {
        let seconds = Int(recording.elapsed)
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

}
