import Foundation

struct DoublePressDetector {
    var interval: TimeInterval = 0.4
    private var firstPress: TimeInterval?
    private var isDown = false

    mutating func receive(isPressed: Bool, at time: TimeInterval) -> Bool {
        guard isPressed else { isDown = false; return false }
        guard !isDown else { return false }
        isDown = true
        return receiveTap(at: time)
    }

    /// One-shot media keys may send presses without a corresponding release.
    mutating func receiveTap(at time: TimeInterval) -> Bool {
        // Some keyboards emit both a Consumer Dictation and a keyboard F5 report.
        if let firstPress, time >= firstPress, time - firstPress < 0.06 { return false }
        if let firstPress, time >= firstPress, time - firstPress <= interval {
            self.firstPress = nil
            return true
        }
        firstPress = time
        return false
    }
}
