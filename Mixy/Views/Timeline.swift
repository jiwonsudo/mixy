import SwiftUI

/// Both decks, each showing its own song: the whole of it as a strip, and the part being heard moving past a
/// fixed playhead. Touch the strip to go there, drag the waveform to line it up with the other, pinch to zoom.
struct Timeline: View {
    @Environment(RemixStudio.self) private var studio
    @AppStorage("cueTone") private var tone = CueTone.standard
    @Environment(\.verticalSizeClass) private var vertical
    private let saved = SavedWaveLook()
    @State private var scale = 36.0         // points per second
    @State private var pinchStart: Double?
    @State private var drag: (side: Side, beats: Double)?

    var body: some View {
        if let a = studio.songA, let b = studio.songB, let plan = shownPlan {
            TimelineView(.animation(paused: !studio.isPlaying)) { _ in
                let now = studio.liveTime
                let curves = (a: DeckCurve(studio.settings, side: .a, bpm: plan.bpm), b: DeckCurve(studio.settings, side: .b, bpm: plan.bpm))
                let atA = plan.a.place(curves.a, at: now), atB = plan.b.place(curves.b, at: now)
                VStack(spacing: 5) {
                    strip(a, .a, atA)
                    VStack(spacing: 4) {
                        lane(a, .a, plan.a, plan, curves.a, now, atA)
                        lane(b, .b, plan.b, plan, curves.b, now, atB)
                    }
                    .overlay { Rectangle().fill(.primary).frame(width: 2).allowsHitTesting(false) }
                    strip(b, .b, atB)
                }
            }
            .simultaneousGesture(MagnifyGesture().onChanged { g in
                let start = pinchStart ?? scale
                pinchStart = start
                scale = min(200, max(3, start * g.magnification))
            }.onEnded { _ in pinchStart = nil })
            .beatClicks(drag?.beats)
        }
    }

    /// The plan with the unfinished drag applied, so the waveform follows the finger.
    private var shownPlan: RemixPlan? {
        guard let a = studio.songA, let b = studio.songB else { return nil }
        var s = studio.settings
        if let drag { if drag.side == .a { s.nudgeA = drag.beats } else { s.nudgeB = drag.beats } }
        return RemixPlan(a: a.analysis, b: b.analysis, settings: s)
    }

    private func strip(_ song: Song, _ side: Side, _ at: Double) -> some View {
        SongStrip(song: song, side: side, cues: studio.settings[cues: side], tone: tone, look: saved.look(stems: true), at: at)
            .frame(height: vertical == .compact ? 20 : 30).padding(.horizontal, 16).courseSpot(.whole(side))
    }

    /// The song straight through, from its first second to its last, wherever the deck has jumped before.
    private func lane(_ song: Song, _ side: Side, _ track: RemixPlan.Track, _ plan: RemixPlan, _ curve: DeckCurve, _ now: Double, _ at: Double) -> some View {
        var straight = track, deck = curve.state(at: now)
        straight.jumps = []; straight.anchorSource = at; straight.anchorOutput = now
        deck.running = 1        // a stopped song is still worth seeing
        return WaveLane(song: song, side: side, track: straight, cues: studio.settings[cues: side], tone: tone, look: saved.look(stems: true), plan: plan, deck: deck,
                        heard: straight.output(at: 0)...straight.output(at: song.analysis.duration), now: now, scale: scale)
            .overlay(alignment: .topLeading) {
                HStack(spacing: 5) {
                    Text(side.letter).font(.caption.bold()).frame(width: 20, height: 20).foregroundStyle(Color(.systemBackground)).background(Color.primary, in: .rect(cornerRadius: 5))
                    Text("\(clock(at)) / \(clock(song.analysis.duration))").font(.caption2.monospacedDigit()).foregroundStyle(Color.primary)
                        .padding(.horizontal, 5).frame(height: 20).background(Color(.systemBackground).opacity(0.8), in: .rect(cornerRadius: 5))
                }
                .padding(6)
            }
            .contentShape(.rect)
            .gesture(moving(side, plan))
            .courseSpot(.lane(side))
            .accessibilityElement()
            .accessibilityLabel("\(song.title) 파형")
            .accessibilityValue("\(nudge(side).formatted(.number.precision(.fractionLength(0...2))))박 이동")
            .accessibilityAdjustableAction { setNudge(side, nudge(side) + ($0 == .increment ? 1 : -1)) }
    }

    private func clock(_ t: Double) -> String { Duration.seconds(max(0, t).rounded(.down)).formatted(.time(pattern: .minuteSecond)) }
    private func nudge(_ side: Side) -> Double { side == .a ? studio.settings.nudgeA : studio.settings.nudgeB }
    private func setNudge(_ side: Side, _ beats: Double) { studio.edit { if side == .a { $0.nudgeA = beats } else { $0.nudgeB = beats } } }

    private func moving(_ side: Side, _ plan: RemixPlan) -> SidewaysDrag {
        SidewaysDrag { _, moved in
            guard pinchStart == nil else { return }
            let beats = nudge(side) + moved / scale * plan.bpm / 60
            drag = (side, studio.settings.quantize ? beats.rounded() : beats)
        } ended: {
            if let drag { setNudge(drag.side, drag.beats) }
            drag = nil
        }
    }
}

/// A whole song from start to end with a line that runs through it. Touching it takes the deck there.
private struct SongStrip: View {
    @Environment(RemixStudio.self) private var studio
    let song: Song, side: Side, cues: [Double?], tone: CueTone, look: WaveLook, at: Double
    @State private var held: Double?

    var body: some View {
        GeometryReader { g in
            let length = song.analysis.duration, scale = g.size.width / length, x = min(length, max(0, held ?? at)) * scale
            WholeSong(song: song, look: look, tone: tone, side: side).equatable()
                .overlay(alignment: .leading) { Rectangle().fill(Color(.systemBackground).opacity(0.55)).frame(width: x) }     // played
                .clipShape(.rect(cornerRadius: 6))
                .overlay(alignment: .topLeading) {
                    ForEach(cues.indices, id: \.self) { i in
                        if let cue = cues[i] { Rectangle().fill(tone.color(i)).frame(width: 3, height: 9).offset(x: cue * scale - 1.5) }
                    }
                }
                .overlay(alignment: .leading) { Capsule().fill(Color.primary).frame(width: 3, height: g.size.height + 4).offset(x: x - 1.5) }
                .contentShape(.rect)
                .gesture(SidewaysDrag { x, _ in held = min(length, max(0, x / scale)) } ended: {
                    if let held { studio.moveDeck(side, to: held) }
                    held = nil
                })
                .simultaneousGesture(SpatialTapGesture().onEnded { studio.moveDeck(side, to: $0.location.x / scale) })
        }
        .sensoryFeedback(.impact(flexibility: .rigid), trigger: studio.deckMoves)
        .accessibilityElement().accessibilityLabel("\(side.letter) 곡 전체에서 지금 위치")
        .accessibilityValue(Duration.seconds(max(0, at)).formatted(.time(pattern: .minuteSecond)))
        .accessibilityAdjustableAction { studio.moveDeck(side, to: at + ($0 == .increment ? 10 : -10)) }
    }
}

struct WholeSong: View, Equatable {
    let song: Song, look: WaveLook, tone: CueTone, side: Side
    static func == (a: Self, b: Self) -> Bool { a.song === b.song && a.look == b.look && a.tone == b.tone && a.side == b.side }
    var body: some View {
        Canvas { context, size in
            let step = song.analysis.duration / (size.width / 2), middle = size.height / 2
            func bar(_ k: Int, _ h: Double) -> CGRect { CGRect(x: Double(k) * 2, y: middle - h * (middle - 1), width: 1.5, height: 2 * h * (middle - 1)) }
            for k in 0..<Int(size.width / 2) {
                let levels = song.levels(from: Double(k) * step, to: Double(k + 1) * step)
                if look.layered {
                    for s in Stem.allCases.sorted(by: { levels[$0.rawValue] > levels[$1.rawValue] }) { context.fill(Path(bar(k, Song.height(levels[s.rawValue]))), with: .color(tone.color(s))) }
                } else { context.fill(Path(bar(k, Song.height(together: levels))), with: look.shading(side, look.step(levels), height: size.height)) }
            }
        }
        .background(Color(.secondarySystemGroupedBackground))
    }
}

/// Whether hot cues, decks and dragged waveforms land on the beat.
struct QuantizeButton: View {
    @Environment(RemixStudio.self) private var studio
    let short: Bool

    var body: some View {
        let on = studio.settings.quantize
        Button { studio.setQuantize(!on) } label: {
            Text((short ? "Q " : "퀀타이즈 ") + (on ? "켬" : "끔")).font(.caption.weight(.semibold)).fixedSize()
                .padding(.horizontal, short ? 8 : 12).frame(height: 30)
                .foregroundStyle(on ? Color(.systemBackground) : Color.soft)
                .background(on ? Color.primary : Color(.tertiarySystemFill), in: .capsule).padding(.vertical, 4).contentShape(.rect)
        }
        .buttonStyle(.plain).sensoryFeedback(.selection, trigger: on)
        .accessibilityLabel("퀀타이즈").accessibilityValue(on ? "켜짐" : "꺼짐")
    }
}

struct WaveLane: View {
    let song: Song, side: Side, track: RemixPlan.Track, cues: [Double?], tone: CueTone, look: WaveLook, plan: RemixPlan, deck: DeckState
    let heard: ClosedRange<Double>      // when there is something to hear
    let now: Double, scale: Double

    var body: some View {
        Canvas { context, size in
            let time = { (x: Double) in now + (x - size.width / 2) / scale }
            let x = { (t: Double) in size.width / 2 + (t - now) * scale }
            context.fill(Path(CGRect(x: x(heard.lowerBound), y: 0, width: (heard.upperBound - heard.lowerBound) * scale, height: size.height)), with: .color(Color(.secondarySystemGroupedBackground)))
            if let fade = track.fadeIn ?? track.fadeOut {
                context.fill(Path(CGRect(x: x(fade.lowerBound), y: 0, width: (fade.upperBound - fade.lowerBound) * scale, height: size.height)), with: .color(.primary.opacity(0.08)))
            }
            var silent = Path(), whole = [Path](repeating: Path(), count: WaveLook.steps), paths = [Path](repeating: Path(), count: 4)
            let (width, gap) = look.shape.column, column = width + gap
            // This song's own beats: when both rows of lines meet, the songs are in time.
            let beat = 60 * track.rate / plan.bpm, left = time(0), right = time(size.width)
            let first = Int(((track.source(at: left) - track.downbeat) / beat).rounded(.down)), last = Int(((track.source(at: right) - track.downbeat) / beat).rounded(.up))
            for i in first...max(first, last) {
                let isBar = i % 4 == 0, source = track.downbeat + Double(i) * beat
                if (isBar ? 4 : 1) * scale * beat < (isBar ? 6 : 12) { continue }
                guard source >= 0, source <= song.analysis.duration else { continue }
                context.fill(Path(CGRect(x: x(track.output(at: source)), y: 0, width: isBar ? 1.5 : 0.5, height: size.height)), with: .color(.primary.opacity(isBar ? 0.4 : 0.2)))
            }
            // Columns are fixed to the song so the shape does not shimmer while scrolling.
            let middle = size.height / 2, sourceStep = column / scale * track.rate, room = (middle - 3) * min(1, look.size / 1.1)
            var k = max(0, (track.source(at: left) / sourceStep).rounded(.down))
            while true {
                let source = k * sourceStep, t = track.output(at: source), px = x(t)
                if t >= right || source > song.analysis.duration { break }
                k += 1
                let levels = song.levels(from: source, to: source + sourceStep)
                let heard = Stem.allCases.map { levels[$0.rawValue] * deck.stems[$0.rawValue] * deck.fader * deck.running * track.level($0, at: t) }
                func add(_ h: Double, to path: inout Path) { look.add(px, h, middle: middle, to: &path) }
                if look.showsMuted { add((look.layered ? Song.height(levels.max()!) : Song.height(together: levels)) * room, to: &silent) }
                guard look.layered else { add(Song.height(together: heard) * room, to: &whole[look.step(heard)]); continue }
                look.addStems(px, heard.map { Song.height($0) * room }, middle: middle, to: &paths)
            }
            context.fill(silent, with: .color(.gray.opacity(0.22)))
            for (i, p) in whole.enumerated() where !p.isEmpty { context.fill(p, with: look.shading(side, i, height: size.height)) }
            for s in Stem.allCases { context.fill(paths[s.rawValue], with: .color(tone.color(s))) }
            for (i, cue) in cues.enumerated() {
                guard let cue else { continue }
                let flag = CGRect(x: x(track.output(at: cue)), y: size.height - 14, width: 14, height: 14)
                context.fill(Path(CGRect(x: flag.minX, y: 0, width: 2, height: size.height)), with: .color(tone.color(i)))
                context.fill(Path(flag), with: .color(tone.color(i)))
                context.draw(Text("\(i + 1)").font(.system(size: 10, weight: .bold)).foregroundStyle(tone.ink(i)), at: CGPoint(x: flag.midX, y: flag.midY))
            }
        }
        .background(Color(.systemGroupedBackground))
        .clipped()
    }
}

extension Song {
    /// Loudness of each stem, in `Stem` order; the whole song at its fullest is 1.
    func levels(from: Double, to: Double) -> [Double] { waves.map { $0.power(from: from, to: to).squareRoot() / full } }

    /// Height in the waveform: a quiet part has to look different from a full one.
    static func height(together levels: [Double]) -> Double { min(1, pow(levels.reduce(0) { $0 + $1 * $1 }.squareRoot(), 1.15)) }
    /// One stem by itself is quieter than the song, so it is lifted a little.
    static func height(_ level: Double) -> Double { min(1, pow(level, 0.8)) }
}
