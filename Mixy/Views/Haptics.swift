import SwiftUI

// Vibration that follows the finger, like notches on real gear. Values also move by themselves when recorded
// changes play back, so nothing here fires unless the control is being touched.

extension View {
    /// Clicks at every tenth of the way, with a firm stop at the ends and, for knobs, in the middle.
    func notches(_ value: Double, touching: Bool, centre: Bool = false) -> some View {
        sensoryFeedback(trigger: Int((value * 10).rounded())) { _, notch in
            guard touching else { return nil }
            if centre && notch == 0 { return .impact(flexibility: .rigid, intensity: 1) }
            if abs(notch) == 10 || (!centre && notch == 0) { return .impact(flexibility: .solid, intensity: 0.8) }
            return .selection
        }
    }

    /// Clicks on every beat that passes under the finger, harder on the first of a bar. Nil when nothing is dragged.
    func beatClicks(_ beats: Double?) -> some View {
        sensoryFeedback(trigger: beats.map { Int($0.rounded(.down)) }) { old, new in
            guard let new, let old else { return new == nil ? .impact(weight: .medium, intensity: 0.7) : .impact(weight: .light, intensity: 0.6) }
            let bar = (min(old, new) + 1...max(old, new)).contains { $0 % 4 == 0 }
            return bar ? .impact(flexibility: .rigid, intensity: 0.8) : .selection
        }
    }
}
