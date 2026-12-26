import SwiftUI

extension RemixStudio.Screen {
    var name: String { self == .passing ? "트랜지션" : "퍼포먼스" }
    var about: String { self == .passing ? "A 노래에서 B 노래로 넘어가는 부분만 꾸며요" : "목소리, 드럼, 효과를 직접 만지며 섞어요" }
    var icon: String { self == .passing ? "point.topleft.down.to.point.bottomright.curvepath.fill" : "dial.medium.fill" }
}
extension Transition.Preset {
    var name: String { switch self { case .auto: "자동"; case .fade: "페이드"; case .rise: "라이즈"; case .blend: "블렌드"; case .echo: "에코"; case .cut: "컷" } }
    var about: String {
        switch self {
        case .auto: "두 노래에 어울리는 방법을 앱이 골라요"
        case .fade: "A가 작아지는 만큼 B가 커져요"
        case .rise: "소리가 얇아지며 떠올랐다가 B가 꽉 차게 들어와요"
        case .blend: "두 노래를 길게 겹쳐서 하나처럼 들려줘요"
        case .echo: "A가 메아리를 남기고 사라지면 B가 시작돼요"
        case .cut: "A가 딱 끝나는 순간 B가 시작돼요"
        }
    }
    /// The same feel when every stem has its own moment.
    var aboutStems: String {
        switch self {
        case .auto: "두 노래에 어울리는 방법으로 하나씩 넘어가요"
        case .fade: "A 소리가 작아지는 만큼 B 소리가 커져요"
        case .rise: "소리가 얇아지며 떠오르는 동안 하나씩 넘어가요"
        case .blend: "A와 B 소리를 길게 겹쳤다가 하나씩 넘어가요"
        case .echo: "A가 메아리를 남기며 하나씩 넘어가요"
        case .cut: "정한 때가 되면 한 번에 바뀌어요"
        }
    }
}
extension Transition.Volume {
    var name: String { switch self { case .overlap: "크게 겹치기"; case .fade: "서서히 바꾸기"; case .inTurn: "차례로"; case .cut: "한 번에 바꾸기" } }
}
extension Transition.Handover {
    var name: String { switch self { case .swap: "가운데서 교대"; case .gradual: "서서히 교대"; case .both: "둘 다 그대로" } }
}
extension Transition.Colour {
    var name: String { switch self { case .none: "없음"; case .rise: "떠오르기"; case .sink: "가라앉기"; case .echo: "메아리" } }
}

/// Only the passage from one song to the next: where it is, how long it takes and how it sounds.
struct PassingView: View {
    @Environment(RemixStudio.self) private var studio
    @Environment(\.verticalSizeClass) private var vertical
    private let saved = SavedWaveLook()
    let pick: (Side) -> Void, showLearn: () -> Void

    init(pick: @escaping (Side) -> Void, showLearn: @escaping () -> Void) { (self.pick, self.showLearn) = (pick, showLearn) }

    var body: some View {
        VStack(spacing: 0) {
            if vertical == .compact {
                HStack(spacing: 16) {
                    editor
                    ScrollView { controls.padding(.vertical, 8) }.frame(width: 300).id(studio.course == nil)
                }
                .padding(.trailing, 16).padding(.top, 8)
            } else {
                TopBar()
                ScrollViewReader { page in ScrollView {
                    VStack(spacing: 18) {
                        VStack(spacing: 12) {
                            editor.frame(height: 452)
                            if saved.colors == .stems, !studio.settings.byStem { StemLegend() }
                        }
                        controls.padding(.horizontal, 16)
                    }.padding(.vertical, 8).id("page")
                }
                .id(studio.course == nil)       // a lesson starts at the top of the page
                .onChange(of: studio.course, initial: true) { _, step in      // on a small iPhone the feels are further down
                    guard let step else { return }
                    Task { if step == .feel { page.scrollTo(CourseStep.Spot.feels) } else { page.scrollTo("page", anchor: .top) } }
                } }
            }
            PassingBar(slim: vertical == .compact)
        }
    }

    private var editor: some View {
        VStack(spacing: 8) {
            SongLine(side: .a, pick: pick).padding(.horizontal, 16)
            if vertical != .compact { Overview(side: .a).padding(.horizontal, 16) }
            PassageEditor()
            if vertical != .compact { Overview(side: .b).padding(.horizontal, 16) }
            SongLine(side: .b, pick: pick).padding(.horizontal, 16)
        }
    }

    private var controls: some View { 
        VStack(spacing: 18) {
            QuantizeSwitch()
            StemSwitch(aligned: vertical != .compact)
            Feels()
            Details()
            Button("믹싱 기초 배우기", systemImage: "graduationcap", action: showLearn).font(.subheadline.weight(.semibold)).frame(minHeight: 44)
        }
    }
}

private struct SongLine: View {
    @Environment(RemixStudio.self) private var studio
    let side: Side
    let pick: (Side) -> Void
    var body: some View {
        let title = (side == .a ? studio.songA : studio.songB)?.title ?? ""
        HStack(spacing: 8) {
            Text(side.letter).font(.caption.bold()).frame(width: 22, height: 22).foregroundStyle(Color(.systemBackground)).background(Color.primary, in: .rect(cornerRadius: 6))
            Button { pick(side) } label: { Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).foregroundStyle(Color.primary).frame(minHeight: 40).contentShape(.rect) }
                .accessibilityLabel("\(side.label) \(title), 바꾸기")
            Spacer(minLength: 0)
            BeatButton(side: side)
        }
    }
}

// MARK: The passage

private enum Line {
    static let volume = Color.primary
}

/// Both songs around the passage, which stays in the middle. Dragging a song changes which part of it is there.
private struct PassageEditor: View {
    @Environment(RemixStudio.self) private var studio
    @AppStorage("cueTone") private var tone = CueTone.standard
    private let saved = SavedWaveLook()
    @State private var drag: (side: Side, width: Double)?

    var body: some View {
        GeometryReader { g in
            if let a = studio.songA, let b = studio.songB, let plan = studio.plan, let fade = plan.a.fadeOut, let how = plan.a.transition {
                let length = fade.upperBound - fade.lowerBound, scale = g.size.width * 0.56 / length, middle = (fade.lowerBound + fade.upperBound) / 2
                ZStack {
                    VStack(spacing: 52) {
                        lane(a, .a, plan, how, middle, scale)
                        lane(b, .b, plan, how, middle, scale)
                    }
                    RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.55), lineWidth: 1.5)
                        .frame(width: length * scale).allowsHitTesting(false)
                    Playhead(middle: middle, scale: scale)
                    HStack(spacing: 14) { PreviewButton().courseSpot(.preview); LengthStepper(how: how).courseSpot(.length) }
                }
            }
        }
        .beatClicks(drag.flatMap { d in
            guard let plan = studio.plan, let fade = plan.a.fadeOut else { return nil }
            return d.width / barWidth(fade, plan) * 4
        })
    }

    @State private var width = 390.0
    private func barWidth(_ fade: ClosedRange<Double>, _ plan: RemixPlan) -> Double { max(12, width * 0.56 / (fade.upperBound - fade.lowerBound) * 240 / plan.bpm) }

    private func lane(_ song: Song, _ side: Side, _ plan: RemixPlan, _ how: Transition, _ middle: Double, _ scale: Double) -> some View {
        var track = side == .a ? plan.a : plan.b
        if let drag, drag.side == side { track.anchorSource -= drag.width / scale * track.rate }     // follows the finger
        return WaveLane(song: song, side: side, track: track, cues: [], tone: tone, look: saved.look(stems: studio.settings.byStem), plan: plan, deck: studio.settings.start[side], heard: 0...plan.duration, now: middle, scale: scale)
            .overlay { Curves(how: how, leaving: side == .a).allowsHitTesting(false) }
            .contentShape(.rect)
            .gesture(moving(side, scale))
            .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
            .courseSpot(.lane(side))
            .accessibilityElement()
            .accessibilityLabel(side == .a ? "\(song.title), 어디서 넘어갈지" : "\(song.title), 어디부터 나올지")
            .accessibilityValue(Duration.seconds(start(side) ?? 0).formatted(.time(pattern: .minuteSecond)))
            .accessibilityAdjustableAction { move(side, bySeconds: ($0 == .increment ? 240 : -240) / plan.bpm) }
    }

    private func moving(_ side: Side, _ scale: Double) -> SidewaysDrag {
        SidewaysDrag { _, moved in drag = (side, moved) } ended: {
            if let drag { move(side, bySeconds: -drag.width / scale) }
            drag = nil
        }
    }

    /// Where in the song the passage begins.
    private func start(_ side: Side) -> Double? { studio.passage(side)?.lowerBound }
    private func move(_ side: Side, bySeconds seconds: Double) {
        guard let plan = studio.plan, let now = start(side) else { return }
        studio.putPassage(side, at: now + seconds * (side == .a ? plan.a : plan.b).rate)
    }
}

/// The whole song at a glance, with the passage in it. Touching it puts the passage there.
private struct Overview: View {
    @Environment(RemixStudio.self) private var studio
    @AppStorage("cueTone") private var tone = CueTone.standard
    private let saved = SavedWaveLook()
    let side: Side
    @State private var held: Double?

    init(side: Side) { self.side = side }

    var body: some View {
        if let song = side == .a ? studio.songA : studio.songB, let part = studio.passage(side) {
            GeometryReader { g in
                let length = song.analysis.duration, scale = g.size.width / length, size = part.upperBound - part.lowerBound
                let from = held ?? part.lowerBound
                WholeSong(song: song, look: saved.look(stems: studio.settings.byStem), tone: tone, side: side)
                    .overlay {      // what is not heard steps back
                        Rectangle().fill(Color(.systemBackground).opacity(0.72))
                            .frame(width: max(0, side == .a ? g.size.width - (from + size) * scale : from * scale))
                            .frame(maxWidth: .infinity, alignment: side == .a ? .trailing : .leading)
                    }
                    .clipShape(.rect(cornerRadius: 6))
                    .overlay(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.1)).strokeBorder(Color.primary, lineWidth: 2)
                            .frame(width: max(10, size * scale), height: g.size.height + 4).offset(x: from * scale)
                    }
                    .contentShape(.rect)
                    .gesture(SidewaysDrag { x, _ in held = min(length - size, max(0, x / scale - size / 2)) } ended: {
                        if let held { studio.putPassage(side, at: held) }
                        held = nil
                    })
                    .simultaneousGesture(SpatialTapGesture().onEnded { studio.putPassage(side, at: $0.location.x / scale - size / 2) })
            }
            .frame(height: 32)
            .sensoryFeedback(.selection, trigger: part.lowerBound)
            .accessibilityHidden(true)      // the waveform below does the same
        }
    }
}

/// How loud a song, its voice and its bass are through the passage.
private struct Curves: View {
    @AppStorage("cueTone") private var tone = CueTone.standard
    let how: Transition, leaving: Bool
    var body: some View {
        Canvas { context, size in
            let left = size.width * 0.22, width = size.width * 0.56
            if let stems = how.stems {      // the colours of the waveform itself show the rest
                for s in Stem.allCases {
                    let x = left + stems[s.rawValue].at * width + (Double(s.rawValue) - 1.5) * 2
                    context.stroke(Path { $0.move(to: .init(x: x, y: 0)); $0.addLine(to: .init(x: x, y: size.height)) }, with: .color(Color(.systemBackground).opacity(0.8)), lineWidth: 4)
                    context.stroke(Path { $0.move(to: .init(x: x, y: 0)); $0.addLine(to: .init(x: x, y: size.height)) }, with: .color(tone.color(s)), style: .init(lineWidth: 2, dash: [5, 4]))
                }
                return
            }
            func draw(_ colour: Color, _ inset: Double, _ level: (Double) -> Double) {
                var p = Path()
                for i in 0...120 {
                    let u = Double(i) / 120, y = inset + (1 - level(u)) * (size.height - 2 * inset)
                    let point = CGPoint(x: left + u * width, y: y)
                    if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
                }
                context.stroke(p, with: .color(Color(.systemBackground).opacity(0.9)), style: .init(lineWidth: 5.5, lineJoin: .round))
                context.stroke(p, with: .color(colour), style: .init(lineWidth: 2.5, lineJoin: .round))
            }
            // A line that would not move says nothing.
            if how.bass != .both, how.volume != .cut { draw(tone.color(.bass), 17) { how.level(.bass, leaving: leaving, $0) } }
            if how.voice != .both, how.volume != .cut { draw(tone.color(.voice), 11) { how.level(.voice, leaving: leaving, $0) } }
            draw(Line.volume, 5) { how.volume(leaving: leaving, $0) }
        }
        .accessibilityHidden(true)
    }
}

private struct Playhead: View {
    @Environment(RemixStudio.self) private var studio
    let middle: Double, scale: Double
    var body: some View {
        GeometryReader { g in
            TimelineView(.animation(paused: !studio.isPlaying)) { _ in
                let x = g.size.width / 2 + ((studio.isPlaying ? studio.liveTime : studio.time) - middle) * scale
                if x >= 0, x <= g.size.width { Rectangle().fill(Color.accentColor).frame(width: 2.5).position(x: x, y: g.size.height / 2) }
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct PreviewButton: View {
    @Environment(RemixStudio.self) private var studio
    @State private var hits = 0
    var body: some View {
        let on = studio.isPlaying && studio.isPreviewing
        Button { hits += 1; if on { studio.pause() } else { studio.previewTransition() } } label: {
            Image(systemName: on ? "stop.fill" : "play.fill").font(.headline).frame(width: 60, height: 40)
                .foregroundStyle(Color.onAccent).background(Color.accentColor, in: .capsule)
        }
        .sensoryFeedback(.impact(weight: .heavy), trigger: hits)
        .accessibilityLabel(on ? "멈추기" : "넘어가는 부분만 듣기")
    }
}

private struct LengthStepper: View {
    @Environment(RemixStudio.self) private var studio
    let how: Transition
    var body: some View {
        let all = Transition.lengths, i = all.firstIndex(of: how.bars) ?? 2
        HStack(spacing: 0) {
            step("minus", "짧게", i > 0 ? all[i - 1] : nil)
            Text("\(how.bars)마디").font(.subheadline.weight(.semibold).monospacedDigit()).frame(width: 56)
            step("plus", "길게", i + 1 < all.count ? all[i + 1] : nil)
        }
        .background(Color(.secondarySystemGroupedBackground), in: .capsule)
        .overlay { Capsule().strokeBorder(Color.primary.opacity(0.15)) }
        .sensoryFeedback(.selection, trigger: how.bars)
    }
    private func step(_ icon: String, _ label: String, _ bars: Int?) -> some View {
        Button { if let bars { studio.shape { $0.bars = bars } } } label: { Image(systemName: icon).font(.subheadline.bold()).frame(width: 42, height: 40).contentShape(.rect) }
            .disabled(bars == nil).accessibilityLabel(label)
    }
}

// MARK: How it sounds

private struct Feels: View {
    @Environment(RemixStudio.self) private var studio
    var body: some View {
        let chosen = studio.chosenPreset
        VStack(alignment: .leading, spacing: 10) {
            Text("넘어가는 느낌").font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(Transition.Preset.allCases, id: \.self) { preset in
                    let on = chosen == preset
                    Button { studio.choose(preset) } label: {
                        Text(preset.name).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
                            .foregroundStyle(on ? Color(.systemBackground) : Color.primary)
                            .background(on ? Color.primary : Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : []).accessibilityHint(studio.settings.byStem ? preset.aboutStems : preset.about)
                }
            }
            .courseSpot(.feels).id(CourseStep.Spot.feels)
            Text(chosen.map { studio.settings.byStem ? $0.aboutStems : $0.about } ?? "직접 바꾼 느낌이에요").font(.footnote).foregroundStyle(Color.soft)
        }
        .sensoryFeedback(.selection, trigger: chosen)
    }
}

private struct QuantizeSwitch: View {
    @Environment(RemixStudio.self) private var studio
    var body: some View {
        let on = studio.settings.quantize
        Toggle(isOn: Binding(get: { on }, set: { studio.setQuantize($0) })) {
            VStack(alignment: .leading, spacing: 2) {
                Text("퀀타이즈").font(.headline)
                Text(on ? "파형을 끌면 마디에 딱 맞게 붙어요" : "마디에 상관없이 놓은 자리에 그대로 있어요").font(.footnote).foregroundStyle(Color.soft)
            }
        }
        .sensoryFeedback(.selection, trigger: on)
    }
}

/// Off, the feel decides everything; on, every stem has its own moment and the feel is how it goes over.
private struct StemSwitch: View {
    @Environment(RemixStudio.self) private var studio
    let aligned: Bool       // under the waveforms, the bars line up with the passage
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: Binding(get: { studio.settings.byStem }, set: { on in studio.edit { $0.byStem = on } })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("STEM별로 넘기기").font(.headline)
                    Text(studio.settings.byStem ? "막대를 끌어 각 소리가 B로 바뀌는 때를 정하세요" : "보이스, 악기, 베이스, 드럼을 따로따로 넘겨요").font(.footnote).foregroundStyle(Color.soft)
                }
            }
            .sensoryFeedback(.selection, trigger: studio.settings.byStem)
            if studio.settings.byStem, let how = studio.plan?.a.transition {
                VStack(spacing: 6) { ForEach(Stem.allCases) { StemRow(stem: $0, how: how, aligned: aligned) } }
            }
        }
    }
}

private struct StemRow: View {
    @AppStorage("cueTone") private var tone = CueTone.standard
    @Environment(RemixStudio.self) private var studio
    let stem: Stem, how: Transition, aligned: Bool

    var body: some View {
        let pass = studio.settings.stems[stem.rawValue], atOnce = how.volume == .cut, fixed = atOnce || pass.at <= 0 || pass.at >= 1     // nothing to spread out
        GeometryReader { g in
            let all = aligned ? g.size.width + 32 : g.size.width, left = aligned ? all * 0.22 - 16 : 62, width = aligned ? all * 0.56 : g.size.width - 62 - 66
            VStack(alignment: .leading, spacing: 1) {
                Text(stem.name).font(.subheadline.weight(.semibold))
                Text(moment(pass.at)).font(.caption2.monospacedDigit()).foregroundStyle(Color.soft)
            }
            .lineLimit(1).minimumScaleFactor(0.8).frame(width: left - 6, height: g.size.height, alignment: .leading)
            bar(pass, width).frame(width: width, height: 40).position(x: left + width / 2, y: g.size.height / 2)
            Button { set { $0.gradual.toggle() } } label: {
                Text(pass.gradual && !atOnce ? "서서히" : "한 번에").font(.caption.weight(.semibold)).frame(width: 54, height: 34)
                    .foregroundStyle(Color.primary).background(Color(.secondarySystemGroupedBackground), in: .capsule).frame(height: 44).contentShape(.rect)
            }
            .buttonStyle(.plain).disabled(fixed).opacity(fixed ? 0.35 : 1)
            .position(x: g.size.width - 27, y: g.size.height / 2)
            .accessibilityLabel("\(stem.name) 바뀌는 방법, \(pass.gradual && !atOnce ? "서서히" : "한 번에")")
        }
        .frame(height: 44)
        .sensoryFeedback(.selection, trigger: moment(pass.at) + "\(pass.gradual)")
    }

    private func bar(_ pass: Transition.StemPass, _ width: Double) -> some View {
        let (from, to) = how.stretch(of: pass), x = pass.at * width
        return ZStack(alignment: .leading) {
            Rectangle().fill(LinearGradient(stops: [.init(color: tone.color(stem), location: from), .init(color: tone.color(stem).opacity(0.22), location: max(from + 0.001, to))], startPoint: .leading, endPoint: .trailing))
            ForEach(1..<max(2, how.bars), id: \.self) { i in Rectangle().fill(Color(.systemBackground).opacity(0.35)).frame(width: 1).offset(x: width * Double(i) / Double(how.bars)) }
            HStack {
                Text("A").foregroundStyle(tone.ink(stem)).opacity(pass.at > 0.12 ? 1 : 0)
                Spacer()
                Text("B").foregroundStyle(Color.primary).opacity(pass.at < 0.88 ? 1 : 0)
            }
            .font(.caption.bold()).padding(.horizontal, 9)
        }
        .clipShape(.rect(cornerRadius: 10))
        .overlay(alignment: .leading) {
            Capsule().fill(Color(.systemBackground)).strokeBorder(Color.primary, lineWidth: 2).frame(width: 12, height: 44).offset(x: min(width - 6, max(-6, x - 6)))
        }
        .contentShape(.rect)
        .gesture(SidewaysDrag { x, _ in put(x / width) })
        .simultaneousGesture(SpatialTapGesture().onEnded { put($0.location.x / width) })
        .accessibilityElement().accessibilityLabel("\(stem.name) 바뀌는 때").accessibilityValue(moment(pass.at))
        .accessibilityAdjustableAction { put(pass.at + ($0 == .increment ? 1 : -1) / Double(steps)) }
    }

    /// Beats in a short passage, half or whole bars in a long one: as fine as a finger can aim.
    private var steps: Int { how.bars * (how.bars <= 4 ? 4 : how.bars == 8 ? 2 : 1) }
    private func put(_ u: Double) {
        let u = min(1, max(0, u)), at = studio.settings.quantize ? (u * Double(steps)).rounded() / Double(steps) : u
        if at != studio.settings.stems[stem.rawValue].at { set { $0.at = at } }
    }
    private func set(_ change: (inout Transition.StemPass) -> Void) { studio.edit { change(&$0.stems[stem.rawValue]) } }
    private func moment(_ u: Double) -> String {
        if u <= 0 { return "처음부터 B" }
        if u >= 1 { return "끝까지 A" }
        let beat = Int((u * Double(how.bars * 4)).rounded())
        return "\(beat / 4 + 1)마디" + (beat % 4 == 0 ? "" : " \(beat % 4 + 1)박")
    }
}

private struct Details: View {
    @AppStorage("cueTone") private var tone = CueTone.standard
    @Environment(RemixStudio.self) private var studio
    var body: some View {
        if let how = studio.plan?.a.transition {
            VStack(spacing: 0) {
                row("볼륨", Line.volume, how.volume, Transition.Volume.allCases, \.name) { v in studio.shape { $0.volume = v } }
                Divider().padding(.leading, 16)
                if how.stems == nil {
                row("보이스", tone.color(.voice), how.voice, Transition.Handover.allCases, \.name) { v in studio.shape { $0.voice = v } }.disabled(how.volume == .cut).opacity(how.volume == .cut ? 0.35 : 1)
                Divider().padding(.leading, 16)
                row("베이스", tone.color(.bass), how.bass, Transition.Handover.allCases, \.name) { v in studio.shape { $0.bass = v } }.disabled(how.volume == .cut).opacity(how.volume == .cut ? 0.35 : 1)
                Divider().padding(.leading, 16)
                }
                row("효과", .clear, how.colour, Transition.Colour.allCases, \.name) { v in studio.shape { $0.colour = v } }
            }
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 14))
        }
    }

    private func row<T: Hashable>(_ title: String, _ colour: Color, _ value: T, _ all: [T], _ name: @escaping (T) -> String, _ set: @escaping (T) -> Void) -> some View {
        Menu {
            Picker(title, selection: Binding(get: { value }, set: set)) { ForEach(all, id: \.self) { Text(name($0)).tag($0) } }
        } label: {
            HStack(spacing: 10) {
                Capsule().fill(colour).frame(width: 4, height: 18)
                Text(title).foregroundStyle(Color.primary)
                Spacer()
                Text(name(value)).foregroundStyle(Color.soft)
                Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(Color.soft)
            }
            .font(.subheadline).padding(.horizontal, 14).frame(minHeight: 48).contentShape(.rect)
        }
        .accessibilityLabel("\(title), \(name(value))")
    }
}

// MARK: The whole thing

private struct PassingBar: View {
    @Environment(RemixStudio.self) private var studio
    let slim: Bool
    @State private var hits = 0

    var body: some View {
        let whole = studio.isPlaying && !studio.isPreviewing
        HStack(spacing: 10) {
            if slim { HomeButton() }
            Button { hits += 1; if whole { studio.pause() } else { studio.playFromStart() } } label: {
                Label(whole ? "멈추기" : "처음부터 듣기", systemImage: whole ? "stop.fill" : "play.fill").font(.subheadline.weight(.semibold)).frame(minHeight: 40)
            }
            .sensoryFeedback(.impact(weight: .medium), trigger: hits)
            if let plan = studio.plan {
                Text("\(clock(studio.time)) / \(clock(plan.duration))").font(.footnote.monospacedDigit()).foregroundStyle(Color.soft).lineLimit(1)
            }
            Spacer(minLength: 0)
            if slim { TempoStepper(); ScreenSwitch() }
            Button("되돌리기", systemImage: "arrow.uturn.backward") { studio.undo() }.labelStyle(.iconOnly).disabled(!studio.canUndo).frame(width: 36, height: 40)
            SaveButton()
        }
        .padding(.horizontal, 16).padding(.vertical, slim ? 4 : 8)
        .background(.bar)
    }
    private func clock(_ t: Double) -> String { Duration.seconds(t).formatted(.time(pattern: .minuteSecond)) }
}
