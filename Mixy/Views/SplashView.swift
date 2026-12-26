import SwiftUI

/// Where the circles of the home screen are, in window coordinates, so that the splash can end there.
@MainActor @Observable
final class SplashStage {
    static let shared = SplashStage()
    var circles: CGRect?
}

/// When the app starts: two circles meet, melt together and settle as those of the home screen.
struct SplashView: View {
    @Environment(\.accessibilityReduceMotion) private var still
    @AppStorage("cueTone") private var tone = CueTone.standard
    @State private var met = false
    @State private var leaving = false
    let done: () -> Void

    var body: some View {
        GeometryReader { g in
            let area = g.frame(in: .global), width = min(g.size.width * 0.62, g.size.height * 0.62, 340), height = width * 520 / 744
            let start = CGRect(x: (g.size.width - width) / 2, y: g.size.height * 0.4 - height / 2, width: width, height: height)
            let home = still ? nil : SplashStage.shared.circles?.offsetBy(dx: -area.minX, dy: -area.minY)
            let place = leaving ? home ?? start : start
            ZStack {
                Color("Paper").opacity(leaving ? 0 : 1)
                circles.frame(width: place.width, height: place.height).position(x: place.midX, y: place.midY)
                    .opacity(leaving ? 0 : 1)
                VStack(spacing: 4) {
                    Text("원하는 믹스를 내 손으로,").font(.system(size: 22, weight: .heavy)).tracking(-0.4)
                    Text("Mixy").font(.system(size: 60, weight: .black)).fontWidth(.expanded)
                }
                .lineLimit(1).minimumScaleFactor(0.6).dynamicTypeSize(.large).foregroundStyle(Color.primary)
                .frame(width: g.size.width - 48, height: 110, alignment: .top)
                .position(x: g.size.width / 2, y: start.maxY + 26 + 55 + (met || still ? 0 : 14))
                .opacity(met && !leaving ? 1 : 0)
            }
        }
        .ignoresSafeArea()
        .contentShape(.rect).onTapGesture { leave() }
        .accessibilityElement().accessibilityLabel("원하는 믹스를 내 손으로, Mixy")
        .task {
            withAnimation(still ? .easeOut(duration: 0.2) : .spring(duration: 0.55, bounce: 0.18)) { met = true }
            try? await Task.sleep(for: .seconds(1.25))
            leave()
        }
    }

    /// Positions are those of the picture, 744 x 520 with circles of radius 250.
    private var circles: some View {
        GeometryReader { g in
            let unit = g.size.width / 744, apart = met || still ? 0 : 190 * unit
            ZStack {
                ForEach(Side.allCases) { side in
                    Circle().fill(tone.color(side)).frame(width: 500 * unit, height: 500 * unit)
                        .position(x: (side == .a ? 260 * unit - apart : 484 * unit + apart), y: 260 * unit)
                }
                .opacity(met ? 0 : 1).animation(.easeIn(duration: 0.3).delay(0.1), value: met)
                Image(tone.blend).resizable().opacity(met ? 1 : 0).animation(.easeOut(duration: 0.3), value: met)
            }
        }
    }

    private func leave() {
        guard !leaving else { return }
        withAnimation(.smooth(duration: 0.45)) { leaving = true } completion: { done() }
    }
}
