import SwiftUI

extension Color {
    init(code: Int) { self.init(red: Double((code >> 16) & 0xFF) / 255, green: Double((code >> 8) & 0xFF) / 255, blue: Double(code & 0xFF) / 255) }
    var code: Int {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: nil)
        return [r, g, b].reduce(0) { $0 << 8 | Int((min(1, max(0, $1)) * 255).rounded()) }
    }
}

/// What the colours of a waveform show. One choice, so that no two settings can disagree.
enum WaveColors: String, CaseIterable, Identifiable {
    case standard, one, gradient, stems, loud, depth, song
    var id: String { rawValue }
    var name: String {
        switch self {
        case .standard: "기본"; case .one: "한 가지 색"; case .gradient: "그라데이션"; case .stems: "소리별 색"
        case .loud: "소리 크기"; case .depth: "저음과 고음"; case .song: "곡마다 다른 색"
        }
    }
    var about: String {
        switch self {
        case .standard: "평소엔 한 색, STEM을 켜면 소리별 색"
        case .one: "언제나 한 색"
        case .gradient: "홈의 두 색이 위아래로"
        case .stems: "보이스, 악기, 베이스, 드럼"
        case .loud: "조용한 곳과 신나는 곳"
        case .depth: "쿵쿵대는 곳과 노래하는 곳"
        case .song: "A와 B를 한눈에"
        }
    }
    /// How it is stored.
    var parts: (layers: WaveLook.Layers, coloring: WaveLook.Coloring) {
        switch self {
        case .standard: (.auto, .one); case .one: (.never, .one); case .gradient: (.never, .gradient); case .stems: (.always, .one)
        case .loud: (.never, .loud); case .depth: (.never, .depth); case .song: (.never, .song)
        }
    }
    init(_ layers: WaveLook.Layers, _ coloring: WaveLook.Coloring) {
        self = layers == .always ? .stems : coloring != .one ? Self.allCases.first { $0.parts.coloring == coloring }! : layers == .auto ? .standard : .one
    }
    func isLayered(stems: Bool) -> Bool { self == .stems || self == .standard && stems }
}

/// How the waveforms are drawn.
struct WaveLook: Equatable {
    enum Coloring: String { case one, song, gradient, loud, depth }
    /// Whether the stems are drawn over each other, each in its own colour.
    enum Layers: String { case auto, never, always }
    enum Shape: String, CaseIterable, Identifiable {
        case bars, thick, dots, solid
        var id: String { rawValue }
        var name: String { switch self { case .bars: "막대"; case .thick: "말랑"; case .dots: "구슬"; case .solid: "채움" } }
        /// Width of a column and the gap after it, in points.
        var column: (width: Double, gap: Double) { switch self { case .bars: (2, 1); case .thick, .dots: (4, 2); case .solid: (2, 0) } }
    }
    var layered: Bool, coloring: Coloring, a: Color, b: Color, shape: Shape, size: Double, showsMuted: Bool, tone: CueTone

    /// The colours a column can have, from one end of the scale to the other.
    static let steps = 8
    func color(_ side: Side, _ step: Int) -> Color {
        switch coloring { case .one, .gradient: a; case .song: side == .b ? b : a; case .loud, .depth: tone.ramp[step] }
    }
    /// Which of them suits these levels, in `Stem` order.
    func step(_ levels: [Double]) -> Int {
        let share: Double
        switch coloring {
        case .one, .song, .gradient: return 0
        case .loud: share = (Song.height(together: levels) - 0.15) / 0.7
        case .depth:
            let p = levels.map { $0 * $0 }, all = p.reduce(0, +)
            share = all > 0 ? (p[Stem.voice.rawValue] + p[Stem.instruments.rawValue]) / all : 0
        }
        return min(Self.steps - 1, max(0, Int(share * Double(Self.steps))))
    }
    func shading(_ side: Side, _ step: Int, height: Double) -> GraphicsContext.Shading {
        coloring == .gradient ? .linearGradient(Gradient(colors: [tone.ramp.first!, tone.ramp.last!]), startPoint: .init(x: 0, y: height * 0.12), endPoint: .init(x: 0, y: height * 0.88)) : .color(color(side, step))
    }
    /// One column of stems from the middle, the tallest at the back. Each is cut off where the next begins,
    /// so that one path per stem is enough. `heights` and `paths` are in `Stem` order.
    func addStems(_ x: Double, _ heights: [Double], middle: Double, to paths: inout [Path]) {
        let width = shape.column.width
        let ordered = heights.enumerated().map { ($0.offset, min(middle - 2, $0.element)) }.filter { $0.1 > 0.3 }.sorted { $0.1 > $1.1 }
        guard let last = ordered.last else { return }
        if shape == .dots {
            paths[last.0].addEllipse(in: CGRect(x: x, y: middle - width / 2, width: width, height: width))
            for y in stride(from: width + 2, through: ordered[0].1 - width / 2, by: width + 2) {
                let s = ordered.last { $0.1 >= y }!.0
                for up in [-y, y] { paths[s].addEllipse(in: CGRect(x: x, y: middle + up - width / 2, width: width, height: width)) }
            }
            return
        }
        for (i, (s, h)) in ordered.enumerated() {
            guard i + 1 < ordered.count else { add(x, h, middle: middle, to: &paths[s]); break }
            let inner = ordered[i + 1].1, r = shape == .thick && i == 0 ? min(width / 2, h - inner) : 0
            let up = CGRect(x: x, y: middle - h, width: width, height: h - inner), down = CGRect(x: x, y: middle + inner, width: width, height: h - inner)
            if r > 0 {
                paths[s].addPath(Path(roundedRect: up, cornerRadii: .init(topLeading: r, topTrailing: r)))
                paths[s].addPath(Path(roundedRect: down, cornerRadii: .init(bottomLeading: r, bottomTrailing: r)))
            } else { paths[s].addRect(up); paths[s].addRect(down) }
        }
    }
    /// One column, `h` up and down from the middle.
    func add(_ x: Double, _ h: Double, middle: Double, to path: inout Path) {
        let width = shape.column.width, h = min(middle - 2, h), r = CGRect(x: x, y: middle - h, width: width, height: 2 * h)
        guard h > 0.3 else { return }
        switch shape {
        case .bars, .solid: path.addRect(r)
        case .thick: path.addRoundedRect(in: r, cornerSize: .init(width: width / 2, height: min(width / 2, h)))
        case .dots:
            path.addEllipse(in: CGRect(x: x, y: middle - width / 2, width: width, height: width))
            for y in stride(from: width + 2, through: h - width / 2, by: width + 2) {
                for up in [-y, y] { path.addEllipse(in: CGRect(x: x, y: middle + up - width / 2, width: width, height: width)) }
            }
        }
    }
}

/// The saved look; views that hold this redraw when it changes.
struct SavedWaveLook: DynamicProperty {
    static let blue = 0x4C66DE, amber = 0xC98A45
    @AppStorage("cueTone") private var tone = CueTone.standard
    @AppStorage("waveLayers") private var layers = WaveLook.Layers.auto
    @AppStorage("waveColoring") private var coloring = WaveLook.Coloring.one
    @AppStorage("waveColorA") var a = blue
    @AppStorage("waveColorB") var b = amber
    @AppStorage("waveShape") var shape = WaveLook.Shape.bars
    @AppStorage("waveSize") var size = 1.0
    @AppStorage("waveMuted") var showsMuted = true

    var colors: WaveColors {
        get { WaveColors(layers, coloring) }
        nonmutating set { (layers, coloring) = newValue.parts }
    }
    /// `stems`: whether the stems are being handled one by one, which is when it helps to see them.
    func look(stems: Bool) -> WaveLook { look(colors, shape, stems: stems) }
    func look(_ colors: WaveColors, _ shape: WaveLook.Shape, stems: Bool = false) -> WaveLook {
        .init(layered: colors.isLayered(stems: stems), coloring: colors.parts.coloring, a: Color(code: a), b: Color(code: b), shape: shape, size: size, showsMuted: showsMuted, tone: tone)
    }
    static let sizes = 0.55...1.1
    var isDefault: Bool { colors == .standard && a == Self.blue && b == Self.amber && shape == .bars && size == 1 && showsMuted }
    func reset() { colors = .standard; a = Self.blue; b = Self.amber; shape = .bars; size = 1; showsMuted = true }
}

/// A made-up stretch of music in a given look: quiet singing first, then everything, and at the end, if asked for, muted sounds.
struct WaveSample: View {
    let look: WaveLook, side: Side
    var large = false

    var body: some View {
        Canvas { context, size in
            let (width, gap) = look.shape.column, middle = size.height / 2, room = large ? (middle - 3) * min(1, look.size / 1.1) : middle
            var whole = [Path](repeating: Path(), count: WaveLook.steps), stems = [Path](repeating: Path(), count: 4), silent = Path()
            for k in 0..<Int(size.width / (width + gap)) {
                let x = Double(k) * (width + gap), u = x / size.width, full = u > 0.4 ? 1.0 : 0.12, beat = exp(-5 * (u * 9).truncatingRemainder(dividingBy: 1))
                let levels = [0.5 * abs(sin(u * 21 + 1)) * (u < 0.7 ? 1 : 0.3), 0.2 + 0.12 * sin(u * 40), 0.55 * full * (0.7 + 0.3 * sin(u * 30)), 0.85 * full * beat]
                if large, u > 0.84 {
                    if look.showsMuted { look.add(x, Song.height(together: levels) * room, middle: middle, to: &silent) }
                } else if look.layered { look.addStems(x, levels.map { Song.height($0) * room }, middle: middle, to: &stems) }
                else { look.add(x, Song.height(together: levels) * room, middle: middle, to: &whole[look.step(levels)]) }
            }
            context.fill(silent, with: .color(.gray.opacity(0.3)))
            for (i, p) in whole.enumerated() where !p.isEmpty { context.fill(p, with: look.shading(side, i, height: size.height)) }
            for s in Stem.allCases { context.fill(stems[s.rawValue], with: .color(look.tone.color(s))) }
        }
        .accessibilityHidden(true)
    }
}

/// How the waveforms look: one choice of colours, one of shape, and the result always in sight.
struct LookView: View {
    private let saved = SavedWaveLook()

    var body: some View {
        VStack(spacing: 0) {
            preview
            Form {
                Section {
                    LazyVGrid(columns: [GridItem(spacing: 10), GridItem()], spacing: 10) {
                        ForEach(WaveColors.allCases) { c in
                            card(c.name, c.about, on: saved.colors == c) { saved.colors = c } sample: {
                                if c == .standard {
                                    HStack(spacing: 6) { WaveSample(look: saved.look(c, saved.shape), side: .a); WaveSample(look: saved.look(c, saved.shape, stems: true), side: .a) }
                                } else if c == .song {
                                    VStack(spacing: 3) { ForEach(Side.allCases) { WaveSample(look: saved.look(c, saved.shape), side: $0) } }
                                } else { WaveSample(look: saved.look(c, saved.shape), side: .a) }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    switch saved.colors {
                    case .standard, .one: SwatchRow(label: "색", code: saved.$a)
                    case .song: SwatchRow(label: "A 색", code: saved.$a, showsLabel: true); SwatchRow(label: "B 색", code: saved.$b, showsLabel: true)
                    case .gradient, .stems, .loud, .depth: EmptyView()
                    }
                } header: { Text("색 · 하나 고르기") } footer: { Text("‘기본’만 STEM을 켤 때 색이 바뀌고, 나머지는 언제나 그대로예요.") }
                Section("모양 · 하나 고르기") {
                    LazyVGrid(columns: [GridItem(spacing: 10), GridItem()], spacing: 10) {
                        ForEach(WaveLook.Shape.allCases) { s in
                            card(s.name, nil, on: saved.shape == s) { saved.shape = s } sample: { WaveSample(look: saved.look(saved.colors, s), side: .a) }
                        }
                    }
                    .padding(.vertical, 4)
                }
                Section {
                    LabeledContent("높이") { Slider(value: saved.$size, in: SavedWaveLook.sizes).accessibilityLabel("파형 높이") }
                    Toggle("꺼진 소리도 흐리게 보기", isOn: saved.$showsMuted)
                }
                Section { Button("파형 기본값으로") { saved.reset() }.disabled(saved.isDefault) }
            }
            .sensoryFeedback(.selection, trigger: saved.colors).sensoryFeedback(.selection, trigger: saved.shape)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("파형 꾸미기").navigationBarTitleDisplayMode(.inline)
    }

    /// Two rows where there are two things to see, one large one otherwise.
    private var preview: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("지금 파형 · \(saved.colors.name), \(saved.shape.name)").font(.subheadline.weight(.semibold))
            VStack(spacing: 6) {
                switch saved.colors {
                case .standard: row("평소", saved.look(stems: false), .a); row("STEM", saved.look(stems: true), .a)
                case .song: row("A", saved.look(stems: false), .a); row("B", saved.look(stems: false), .b)
                default: WaveSample(look: saved.look(stems: false), side: .a, large: true)
                }
            }
            .frame(height: 130)
            if saved.colors == .stems || saved.colors == .standard { StemLegend() }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16))
        .padding(.horizontal, 16).padding(.vertical, 8)
        .accessibilityElement(children: .ignore).accessibilityLabel("지금 파형, \(saved.colors.name), \(saved.shape.name)")
    }
    private func row(_ name: String, _ look: WaveLook, _ side: Side) -> some View {
        HStack(spacing: 10) { Text(name).font(.caption.weight(.semibold)).foregroundStyle(Color.soft).frame(width: 40, alignment: .leading); WaveSample(look: look, side: side, large: true) }
    }

    private func card(_ name: String, _ about: String?, on: Bool, _ choose: @escaping () -> Void, @ViewBuilder sample: () -> some View) -> some View {
        Button(action: choose) {
            VStack(spacing: 6) {
                sample().frame(height: 40)
                HStack(spacing: 4) {
                    if on { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor) }
                    Text(name).fontWeight(on ? .bold : .medium).foregroundStyle(Color.primary)
                }
                .font(.footnote)
                if let about { Text(about).font(.caption2).foregroundStyle(Color.soft).multilineTextAlignment(.center) }
            }
            .padding(8).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(on ? Color.accentColor.opacity(0.1) : .clear, in: .rect(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(on ? Color.accentColor : Color(.separator), lineWidth: on ? 2 : 1) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore).accessibilityLabel(name).accessibilityHint(about ?? "").accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

/// Which colour is which sound.
struct StemLegend: View {
    @AppStorage("cueTone") private var tone = CueTone.standard
    var body: some View {
        HStack(spacing: 14) {
            ForEach(Stem.allCases) { s in
                HStack(spacing: 5) { RoundedRectangle(cornerRadius: 3).fill(tone.color(s)).frame(width: 10, height: 10); Text(s.name) }
            }
        }
        .font(.caption).foregroundStyle(Color.soft).accessibilityHidden(true)
    }
}

/// Ready colours, and the system colour picker for any other.
private struct SwatchRow: View {
    let label: String
    @Binding var code: Int
    var showsLabel = false
    private static let ready: [(name: String, code: Int)] = [
        ("파랑", SavedWaveLook.blue), ("청록", 0x14A39A), ("초록", 0x3FA34D), ("앰버", SavedWaveLook.amber), ("분홍", 0xE62E78), ("보라", 0x8557E0), ("회색", 0x7A7F87)]

    var body: some View {
        HStack(spacing: 0) {
            if showsLabel { Text(label).font(.subheadline).fixedSize().padding(.trailing, 4) }
            ForEach(Self.ready, id: \.code) { c in
                Button { code = c.code } label: {
                    Circle().fill(Color(code: c.code)).frame(width: 28, height: 28)
                        .overlay { if c.code == code { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white) } }
                        .frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(label) \(c.name)").accessibilityAddTraits(c.code == code ? .isSelected : [])
            }
            ColorPicker(label, selection: Binding(get: { Color(code: code) }, set: { code = $0.code }), supportsOpacity: false)
                .labelsHidden().frame(maxWidth: .infinity).accessibilityLabel("\(label) 직접 고르기")
        }
    }
}
