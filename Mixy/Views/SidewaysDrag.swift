import SwiftUI

/// A drag to the left or right. One that starts up or down is left to the page, so that it scrolls from anywhere.
struct SidewaysDrag: UIGestureRecognizerRepresentable {
    /// Where the finger is, and how far it has gone.
    let changed: (_ x: Double, _ moved: Double) -> Void
    var ended: () -> Void = {}

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let pan = gesture as? UIPanGestureRecognizer else { return true }
            let v = pan.velocity(in: pan.view)
            return abs(v.x) > abs(v.y)
        }
    }
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }
    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1      // two fingers zoom
        pan.delegate = context.coordinator
        return pan
    }
    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        switch pan.state {
        case .began, .changed: changed(context.converter.localLocation.x, Double(context.converter.localTranslation?.x ?? 0))
        case .ended, .cancelled, .failed: ended()
        default: break
        }
    }
}
