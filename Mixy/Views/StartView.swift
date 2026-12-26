import SwiftUI

/// The first screen: the two circles of the app icon are the two songs. Each fills up while its song is
/// being prepared, and they melt into each other where they meet.
struct StartView: View {
    @Environment(RemixStudio.self) private var studio
    @Environment(\.verticalSizeClass) private var vertical
    let pick: (Side) -> Void
    let showLibrary: () -> Void, showLearn: () -> Void
    @State private var showTone = false

    var body: some View {
        Group {
            if vertical == .compact {
                HStack(spacing: 32) {
                    SongCircles(pick: pick).frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: 14) { header; Spacer(minLength: 0); headline; names; Spacer(minLength: 0); resume; learn }.frame(maxWidth: .infinity)
                }
                .padding(.vertical, 14)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    Spacer(minLength: 16)
                    headline
                    Spacer(minLength: 20)
                    SongCircles(pick: pick).frame(maxWidth: 460).frame(maxWidth: .infinity)
                    names.padding(.top, 22)
                    Spacer(minLength: 20)
                    resume.padding(.bottom, 16)
                    learn
                }
                .padding(.top, 8).padding(.bottom, 16)
            }
        }
        .padding(.horizontal, 24)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var header: some View {
        HStack {
            Text("Mixy").font(.system(size: 24, weight: .black)).fontWidth(.expanded).accessibilityAddTraits(.isHeader)
            Spacer()
            Button { showTone = true } label: { Image(systemName: "paintpalette").font(.body.weight(.semibold)).frame(width: 44, height: 44).contentShape(.rect) }
                .accessibilityLabel("꾸미기")
            Button(action: showLibrary) { Text("내 리믹스").font(.subheadline.weight(.semibold)).frame(minHeight: 44).contentShape(.rect) }
        }
        .foregroundStyle(Color.primary)
        .sheet(isPresented: $showTone) { ToneView() }
    }

    private var headline: some View {
        Text(studio.isResting ? "하던 믹스를\n이어서 할까요?" : studio.isReady ? "준비 끝!\n이제 섞어봐요" : studio.isLoading ? "잘 섞이게\n준비하고 있어요" : "어떤 두 곡을\n섞어볼까요?")
            .font(.system(size: vertical == .compact ? 28 : 40, weight: .heavy)).tracking(-0.8).lineSpacing(2)
            .minimumScaleFactor(0.7).contentTransition(.opacity).animation(.smooth, value: studio.isLoading).animation(.smooth, value: studio.isReady)
    }

    private var names: some View {
        HStack(alignment: .top, spacing: 20) { SongName(side: .a, pick: pick); SongName(side: .b, pick: pick) }
    }

    private var isBusy: Bool { studio.isLoading || studio.isReady && !studio.isResting }

    @ViewBuilder private var resume: some View {
        if studio.isResting {
            Button { studio.resume() } label: {
                Text("이어서 하기").font(.headline).frame(maxWidth: .infinity, minHeight: 52)
                    .foregroundStyle(Color("Paper")).background(Color.primary, in: .rect(cornerRadius: 16)).contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }

    private var learn: some View {
        Button(action: showLearn) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("처음이라면").font(.footnote).foregroundStyle(Color.soft)
                    Text("믹싱 기초 배우기").font(.headline)
                }
                Spacer()
                Image(systemName: "arrow.right").font(.headline)
            }
            .padding(.vertical, 12).overlay(alignment: .top) { Rectangle().fill(Color.primary).frame(height: 1.5) }
            .foregroundStyle(Color.primary).contentShape(.rect)
        }
        .buttonStyle(.plain).disabled(isBusy).opacity(isBusy ? 0.35 : 1)
        .accessibilityLabel("믹싱 기초 배우기")
    }
}

private struct SongCircles: View {
    @Environment(RemixStudio.self) private var studio
    @Environment(\.accessibilityReduceMotion) private var still
    @AppStorage("cueTone") private var tone = CueTone.standard
    @State private var hits = 0
    let pick: (Side) -> Void

    var body: some View {
        // Positions are those of the picture, 744 x 520 with circles of radius 250.
        GeometryReader { g in
            let unit = g.size.width / 744
            ZStack {
                Image(tone.blend).resizable().opacity(0.2)
                TimelineView(.animation(minimumInterval: 1 / 30, paused: still || !studio.isLoading)) { t in
                    Image(tone.blend).resizable().mask {
                        Liquid(a: level(.a), b: level(.b), phase: t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1000) * 2)
                            .animation(still ? nil : .smooth(duration: 0.6), value: [level(.a), level(.b)])
                    }
                }
                ForEach(Side.allCases, id: \.self) { side in
                    Button { hits += 1; pick(side) } label: { symbol(side).frame(width: 300 * unit, height: 500 * unit).contentShape(.rect) }
                        .buttonStyle(.plain)
                        .position(x: (side == .a ? 185 : 559) * unit, y: 260 * unit)
                        .accessibilityLabel(side.label + " 고르기").accessibilityIdentifier("slot-\(side.rawValue)")
                }
            }
        }
        .aspectRatio(744 / 520, contentMode: .fit)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { SplashStage.shared.circles = $0 }
        .sensoryFeedback(.impact(weight: .medium), trigger: hits)
        .sensoryFeedback(.success, trigger: Side.allCases.filter { isDone($0) }.count) { $1 > $0 }     // with each tick
    }

    private func isDone(_ side: Side) -> Bool { if case .ready = studio.slot(side) { true } else { false } }

    /// How full a circle is.
    private func level(_ side: Side) -> Double {
        switch studio.slot(side) { case .empty, .failed: 0; case .loading(_, _, let p): 0.06 + p * 0.94; case .ready: 1 }
    }

    @ViewBuilder private func symbol(_ side: Side) -> some View {
        let full = level(side) > 0.55
        Group {
            switch studio.slot(side) {
            case .empty: Image(systemName: "plus")
            case .loading(_, _, let p): Text("\(Int(p * 100))").monospacedDigit().contentTransition(.numericText())
            case .ready: Image(systemName: "checkmark")
            case .failed: Image(systemName: "arrow.clockwise")
            }
        }
        .font(.system(size: 34, weight: .bold)).foregroundStyle(full ? tone.ink(side) : Color.primary)
    }
}

/// One surface over both circles, running from the level of one song to that of the other where they meet.
private struct Liquid: Shape {
    var a: Double, b: Double, phase: Double
    var animatableData: AnimatablePair<Double, Double> {
        get { .init(a, b) }
        set { a = newValue.first; b = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        for i in 0...96 {
            let x = Double(i) / 96, t = min(1, max(0, (x - 0.31) / 0.38)), level = a + (b - a) * t * t * (3 - 2 * t)
            let ripple = 0.014 * sin(x * 13 + phase) * min(1, 8 * level, 8 * (1 - level))
            p.addLine(to: CGPoint(x: rect.minX + x * rect.width, y: rect.maxY - (level + ripple) * rect.height))
        }
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

/// What is in a circle, in words.
private struct SongName: View {
    @Environment(RemixStudio.self) private var studio
    let side: Side
    let pick: (Side) -> Void

    var body: some View {
        Button { pick(side) } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline).foregroundStyle(Color.primary).lineLimit(1)
                Text(subtitle).font(.footnote).foregroundStyle(Color.soft).multilineTextAlignment(.leading).lineLimit(3, reservesSpace: false)
            }
            .frame(maxWidth: .infinity, minHeight: 58, alignment: .topLeading).contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private var title: String {
        switch studio.slot(side) {
        case .empty: side.label
        case .loading(let title, _, _): title
        case .ready(let song): song.title
        case .failed: "다른 노래를 골라 주세요"
        }
    }
    private var subtitle: String {
        switch studio.slot(side) {
        case .empty: "내 파일에서 고르기"
        case .loading(_, let message, _): message
        case .ready: "준비됐어요. 눌러서 바꾸기"
        case .failed(let message): message
        }
    }
}
