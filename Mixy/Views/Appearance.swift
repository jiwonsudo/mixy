import SwiftUI

/// Light, dark, or as the iPhone is set.
enum Appearance: String, CaseIterable, Identifiable {
    case light, dark, system
    var id: String { rawValue }
    var name: String { switch self { case .light: "화이트"; case .dark: "다크"; case .system: "시스템 설정" } }
    fileprivate var style: UIUserInterfaceStyle { switch self { case .light: .light; case .dark: .dark; case .system: .unspecified } }
}

struct AppearancePicker: View {
    @AppStorage("appearance") private var appearance = Appearance.system
    var body: some View {
        Picker("화면 모드", selection: $appearance) { ForEach(Appearance.allCases) { Text($0.name).tag($0) } }.pickerStyle(.segmented)
            .sensoryFeedback(.selection, trigger: appearance)
    }
}

/// Sets the whole window, so that open sheets change along with what is behind them.
struct AppearanceSetter: UIViewRepresentable {
    @AppStorage("appearance") private var appearance = Appearance.system

    final class Probe: UIView {
        var style = UIUserInterfaceStyle.unspecified { didSet { apply() } }
        override func didMoveToWindow() { super.didMoveToWindow(); apply() }
        private func apply() { if let window, window.overrideUserInterfaceStyle != style { window.overrideUserInterfaceStyle = style } }
    }
    func makeUIView(context: Context) -> Probe { let v = Probe(); v.isUserInteractionEnabled = false; v.style = appearance.style; return v }
    func updateUIView(_ view: Probe, context: Context) { view.style = appearance.style }
}

extension Color {
    init(light: Int, dark: Int) { self.init(UIColor { UIColor(Color(code: $0.userInterfaceStyle == .dark ? dark : light)) }) }
    /// Small print. The system's secondary grey is too faint for it on a light background.
    static let soft = Color(light: 0x5C5E66, dark: 0xABADB7)
    /// On the accent colour, on `record` and on `good`.
    static let onAccent = Color(light: 0xFFFFFF, dark: 0x0B0D14)
    static let record = Color(light: 0xC9101E, dark: 0xFF7168)
    static let good = Color(light: 0x1D7F38, dark: 0x3DD565)
}
