import SwiftUI

extension Side {
    var letter: String { self == .a ? "A" : "B" }
    var label: String { self == .a ? "첫 번째 노래" : "두 번째 노래" }
}
extension Stem {
    var name: String { ["보이스", "악기", "베이스", "드럼"][rawValue] }
    var icon: String { ["music.mic", "pianokeys", "guitars.fill", "circle.grid.cross.fill"][rawValue] }
}
extension Effect {
    var name: String { switch self { case .filter: "필터"; case .echo: "에코"; case .space: "공간"; case .crush: "크러시" } }
}
/// The home screen once two songs are in: waveforms first, a deck of controls for each song.
/// Upright, the decks sit under the waveforms; sideways, they sit left and right like a DJ controller.
struct MixerView: View {
    @Environment(RemixStudio.self) private var studio
    @Environment(\.verticalSizeClass) private var vertical
    let pick: (Side) -> Void
    let showDetails: () -> Void
    private var line: some View { Color(.separator).frame(width: 1).frame(maxHeight: .infinity) }

    var body: some View {
        if vertical == .compact {
            VStack(spacing: 8) {
                VStack(spacing: 8) {
                    Timeline().frame(maxHeight: .infinity).padding(.top, 6)
                    HStack(spacing: 10) {
                        DeckPanel(side: .a, wide: true, pick: pick)
                        VStack(spacing: 4) { line; QuantizeButton(short: true); line }
                        DeckPanel(side: .b, wide: true, pick: pick)
                    }
                    .frame(height: 128).padding(.horizontal, 16)
                }
                TransportBar(slim: true, showDetails: showDetails)
            }
        } else {
            VStack(spacing: 0) {
                TopBar(showDetails: showDetails)
                ScrollView {
                    VStack(spacing: 10) {
                        Timeline().frame(height: 226)
                        HStack(spacing: 10) {
                            QuantizeButton(short: false)
                            Text(studio.settings.quantize ? "누르거나 놓으면 박자에 딱 맞춰져요" : "누르거나 놓은 자리 그대로예요").font(.caption).foregroundStyle(Color.soft).lineLimit(1).minimumScaleFactor(0.8)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 16)
                        DeckPanel(side: .a, wide: false, pick: pick).padding(.horizontal, 16)
                        DeckPanel(side: .b, wide: false, pick: pick).padding(.horizontal, 16)
                    }
                    .padding(.vertical, 4)
                }
                .id(studio.course == nil)       // a lesson starts at the top of the page
                TransportBar(slim: false, showDetails: showDetails)
            }
        }
    }
}

// MARK: Deck

private struct DeckPanel: View {
    @Environment(RemixStudio.self) private var studio
    let side: Side, wide: Bool
    let pick: (Side) -> Void

    var body: some View {
        let song = side == .a ? studio.songA : studio.songB
        VStack(spacing: wide ? 6 : 8) {
            HStack(spacing: 8) {
                DeckPlay(side: side).courseSpot(.deck(side))
                Text(side.letter).font(.caption.bold()).frame(width: 22, height: 22).foregroundStyle(Color(.systemBackground)).background(Color.primary, in: .rect(cornerRadius: 6))
                Button { pick(side) } label: {
                    Text(song?.title ?? "").font(.subheadline.weight(.semibold)).lineLimit(1).foregroundStyle(Color.primary)
                }
                .accessibilityLabel("\(side.label) \(song?.title ?? ""), 바꾸기")
                Spacer(minLength: 0)
                BeatButton(side: side).courseSpot(.info(side))
            }
            if wide {
                HStack(spacing: 10) {
                    VStack(spacing: 6) { stems; cues }
                    effect
                    Fader(side: side, upright: true).frame(width: 28)
                }
            } else {
                stems
                cues
                HStack(spacing: 14) { Fader(side: side, upright: false); effect }.frame(height: 46)
            }
        }
        .padding(wide ? 0 : 10)
        .background(wide ? .clear : Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16))
    }

    private var stems: some View { HStack(spacing: 6) { ForEach(Stem.allCases) { StemPad(side: side, stem: $0).courseSpot(.stem(side, $0)) } } }
    private var cues: some View { HStack(spacing: 6) { ForEach(0..<4, id: \.self) { CuePad(side: side, index: $0).courseSpot(.cue(side, $0)) } } }
    private var effect: some View {
        let layout = wide ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 4))
        return layout { EffectKnob(side: side).frame(width: 46, height: 46).courseSpot(.effect(side)); EffectMenu(side: side) }
    }
}

// The parts below that show a value over time are views of their own. If a whole deck or the transport bar were
// redrawn during playback, an open menu inside it would be rebuilt many times a second and ignore taps.

private struct DeckPlay: View {
    @Environment(RemixStudio.self) private var studio
    let side: Side
    @State private var hits = 0

    var body: some View {
        let on = studio.isPlaying && studio.isRunning(side)
        Button { studio.toggleDeck(side); hits += 1 } label: {
            Image(systemName: on ? "stop.fill" : "play.fill").font(.subheadline)
                .frame(width: 48, height: 34)
                .foregroundStyle(on ? Color.onAccent : Color.primary)
                .background(on ? Color.accentColor : Color(.tertiarySystemFill), in: .capsule)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact(weight: .heavy), trigger: hits)
        .accessibilityLabel("\(side.letter) \(on ? "정지" : "재생")")
    }
}

private struct StemPad: View {
    @Environment(RemixStudio.self) private var studio
    @AppStorage("cueTone") private var tone = CueTone.standard
    let side: Side, stem: Stem
    @State private var hits = 0

    var body: some View {
        let control = Control(side: side, part: .stem(stem)), on = studio.value(control) > 0.01
        Button { studio.set(control, to: on ? 0 : 1); hits += 1 } label: {
            VStack(spacing: 2) { Image(systemName: stem.icon).font(.footnote).frame(height: 16); Text(stem.name).font(.caption2) }
                .fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44)
                .foregroundStyle(on ? tone.ink(stem) : .soft)
                .background(on ? tone.color(stem) : Color(.tertiarySystemFill), in: .rect(cornerRadius: 10))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact(weight: .medium), trigger: hits)
        .accessibilityLabel("\(side.letter) \(stem.name)").accessibilityValue(on ? "켜짐" : "꺼짐")
    }
}

/// Tap to jump there, or to set the cue if it is empty; hold to change or delete it.
private struct CuePad: View {
    @Environment(RemixStudio.self) private var studio
    @AppStorage("cueTone") private var tone = CueTone.standard
    let side: Side, index: Int
    @State private var hits = 0

    var body: some View {
        let cue = studio.settings[cues: side][index]
        let place = cue.map { Duration.seconds($0.rounded(.down)).formatted(.time(pattern: .minuteSecond)) }
        Button { studio.hotCue(side, index); hits += 1 } label: {
            HStack(spacing: 3) {
                if let place { Text("\(index + 1)").fontWeight(.heavy); Text(place).monospacedDigit() } else { Image(systemName: "plus") }
            }
            .font(.caption2).lineLimit(1).minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, minHeight: 38, maxHeight: 38)
            .foregroundStyle(cue == nil ? Color.soft : tone.ink(index))
            .background(cue == nil ? Color(.tertiarySystemFill) : tone.color(index), in: .rect(cornerRadius: 10))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("지금 위치로 지정", systemImage: "mappin") { studio.setCue(side, index) }
            if cue != nil { Button("핫큐 지우기", systemImage: "trash", role: .destructive) { studio.edit { $0[cues: side][index] = nil } } }
        }
        .sensoryFeedback(.impact(flexibility: .rigid), trigger: hits)
        .accessibilityLabel("\(side.letter) 핫큐 \(index + 1)").accessibilityValue(place ?? "비어 있음")
        .accessibilityHint(cue == nil ? "지금 위치를 저장해요" : "저장한 위치로 점프해요")
    }
}

private struct Fader: View {
    @Environment(RemixStudio.self) private var studio
    let side: Side, upright: Bool
    @State private var touching = false

    var body: some View {
        let control = Control(side: side, part: .fader)
        let level = Binding(get: { studio.value(control) }, set: { studio.set(control, to: $0) })
        if upright {
            UprightFader(value: level).accessibilityLabel("\(side.letter) 음량")
        } else {
            HStack(spacing: 8) {
                Image(systemName: "speaker.wave.2.fill").font(.caption).foregroundStyle(Color.soft).accessibilityHidden(true)
                Slider(value: level, in: 0...1) { touching = $0 }.tint(Color(light: 0x000000, dark: 0x8D909C)).accessibilityLabel("\(side.letter) 음량")
                    .notches(level.wrappedValue, touching: touching)
            }
        }
    }
}

private struct UprightFader: View {
    @Binding var value: Double
    @State private var start: Double?

    var body: some View {
        GeometryReader { g in
            let travel = max(1, g.size.height - 16)
            ZStack(alignment: .bottom) {
                Capsule().fill(Color(.tertiarySystemFill)).frame(width: 5)
                Capsule().fill(Color.primary).frame(width: 5, height: 8 + travel * value)
                RoundedRectangle(cornerRadius: 4).fill(Color(.systemBackground)).stroke(Color.primary, lineWidth: 1.5)
                    .frame(width: 26, height: 16).offset(y: -travel * value)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 1).onChanged { d in
                let from = start ?? value
                start = from
                value = min(1, max(0, from - d.translation.height / travel))
            }.onEnded { _ in start = nil })
        }
        .notches(value, touching: start != nil)
        .accessibilityElement().accessibilityValue("\(Int((value * 100).rounded()))%")
        .accessibilityAdjustableAction { value = min(1, max(0, value + ($0 == .increment ? 0.1 : -0.1))) }
    }
}

private struct EffectKnob: View {
    @Environment(RemixStudio.self) private var studio
    let side: Side

    var body: some View {
        let control = Control(side: side, part: .effect), kind = side == .a ? studio.settings.effectA : studio.settings.effectB
        Knob(value: Binding(get: { studio.value(control) }, set: { studio.set(control, to: $0) }), label: "\(side.letter) \(kind.name)")
    }
}

func tempo(_ bpm: Double) -> String { bpm.formatted(.number.precision(.fractionLength(0...1))) }

/// Tempo of the whole remix, and which song it was taken from.
struct TempoBadge: View {
    @Environment(RemixStudio.self) private var studio
    var body: some View {
        if let plan = studio.plan {
            let from = studio.tempoBase.map { "\($0.letter) 기준" } ?? "직접 맞춤"
            VStack(spacing: 0) {
                Text("\(tempo(plan.bpm)) BPM").font(.caption.weight(.semibold).monospacedDigit())
                Text(from).font(.caption2).foregroundStyle(Color.soft)
            }
            .fixedSize().accessibilityElement(children: .ignore).accessibilityLabel("전체 빠르기 \(tempo(plan.bpm)) BPM, \(from)")
        }
    }
}

/// The same with − and + around it; tapping the number goes back to the song's own tempo.
struct TempoStepper: View {
    @Environment(RemixStudio.self) private var studio
    @State private var hits = 0

    var body: some View {
        HStack(spacing: 0) {
            step("minus", "전체 1 BPM 느리게", -1)
            Button { studio.setRemixBPM(to: nil); hits += 1 } label: { TempoBadge().frame(minWidth: 58, minHeight: 36).contentShape(.rect) }
                .allowsHitTesting(studio.tempoBase == nil).accessibilityHint(studio.tempoBase == nil ? "누르면 노래 빠르기로 돌아가요" : "")
            step("plus", "전체 1 BPM 빠르게", 1)
        }
        .buttonStyle(.plain)
        .background(Color(.secondarySystemGroupedBackground), in: .capsule)
        .sensoryFeedback(.impact(flexibility: .rigid), trigger: hits)
    }

    private func step(_ icon: String, _ label: String, _ by: Double) -> some View {
        Button { studio.stepRemixBPM(by); hits += 1 } label: {
            Image(systemName: icon).font(.subheadline.weight(.semibold)).foregroundStyle(Color.accentColor).frame(width: 36, height: 36).contentShape(.rect)
        }
        .buttonRepeatBehavior(.enabled).accessibilityLabel(label)
    }
}

/// Tempo and key of a song. A tap on the tempo makes this song the one the other follows; the key opens the panel that corrects both.
struct BeatButton: View {
    @Environment(RemixStudio.self) private var studio
    let side: Side
    @State private var showing = false
    @State private var switches = 0

    var body: some View {
        if let song = side == .a ? studio.songA : studio.songB {
            let key = (side == .a ? studio.settings.keyA : studio.settings.keyB) ?? song.analysis.key
            let own = tempo(studio.bpm(side)), heard = tempo(studio.heardBPM(side)), leads = studio.tempoBase == side
            HStack(spacing: 6) {
                Button { studio.switchTempoBase(side); switches += 1 } label: {
                    HStack(spacing: 4) {
                        if leads { Text("기준").fontWeight(.bold) }
                        Text("\(own == heard ? own : own + "→" + heard) BPM").monospacedDigit()
                    }
                    .foregroundStyle(leads ? Color(.systemBackground) : Color.primary)
                    .padding(.horizontal, 8).frame(minHeight: 26)
                    .background(leads ? Color.primary : Color(.tertiarySystemFill), in: .capsule).padding(.vertical, 4).contentShape(.rect)
                }
                .accessibilityLabel("\(side.letter) 빠르기").accessibilityValue("\(own) BPM, \(leads ? "기준" : "리믹스에서는 \(heard)")")
                .accessibilityHint(leads ? "누르면 다른 노래가 기준이 돼요" : "누르면 이 노래가 기준이 돼요")
                Button { showing = true } label: {
                    HStack(spacing: 3) { Text(key.shortName); Image(systemName: "chevron.down").imageScale(.small) }
                        .foregroundStyle(Color.soft).frame(minWidth: 32, minHeight: 34).contentShape(.rect)
                }
                .accessibilityLabel("\(side.letter) BPM 고치기").accessibilityValue("키 \(key.name)")
            }
            .font(.caption).fixedSize().buttonStyle(.plain)
            .sensoryFeedback(.impact(flexibility: .rigid), trigger: switches)
            .sheet(isPresented: $showing) { BeatView(side: side) }
        }
    }
}

private struct EffectMenu: View {
    @Environment(RemixStudio.self) private var studio
    let side: Side

    var body: some View {
        let kind = side == .a ? studio.settings.effectA : studio.settings.effectB
        Menu {
            ForEach(Effect.allCases) { e in
                Button { studio.edit { if side == .a { $0.effectA = e } else { $0.effectB = e } } } label: { Text(e.name); if e == kind { Image(systemName: "checkmark") } }
            }
        } label: {
            HStack(spacing: 2) { Text(kind.name); Image(systemName: "chevron.down").imageScale(.small) }
                .font(.caption.weight(.semibold)).foregroundStyle(Color.primary).frame(width: 64, height: 26).contentShape(.rect)
        }
        .accessibilityLabel("\(side.letter) CFX 종류, \(kind.name)")
    }
}

/// A DJ-style colour knob: centre is off, double-tap returns to it.
private struct Knob: View {
    @Binding var value: Double
    let label: String
    @State private var start: Double?
    @State private var resets = 0

    var body: some View {
        ZStack {
            Circle().trim(from: 0, to: 0.75).stroke(Color(.tertiarySystemFill), style: .init(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(135))
            Circle().trim(from: 0.375 + min(0, value) * 0.375, to: 0.375 + max(0, value) * 0.375)
                .stroke(Color.accentColor, style: .init(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(135)).opacity(value == 0 ? 0 : 1)
            Circle().fill(Color(.systemGray4)).padding(8)
            Capsule().fill(Color.primary).frame(width: 3, height: 12).offset(y: -9).rotationEffect(.degrees(value * 135))
        }
        .contentShape(.circle)
        .highPriorityGesture(DragGesture(minimumDistance: 2).onChanged { g in
            let from = start ?? value
            start = from
            let x = max(-1, min(1, from + (g.translation.width - g.translation.height) / 110))
            value = abs(x) < 0.06 ? 0 : x
        }.onEnded { _ in start = nil })
        .onTapGesture(count: 2) { value = 0; resets += 1 }
        .notches(value, touching: start != nil, centre: true)
        .sensoryFeedback(.impact(flexibility: .rigid), trigger: resets)
        .accessibilityElement().accessibilityLabel(label).accessibilityValue(value == 0 ? "꺼짐" : "\(Int(value * 100))")
        .accessibilityAdjustableAction { value = max(-1, min(1, ((value + ($0 == .increment ? 0.1 : -0.1)) * 10).rounded() / 10)) }
    }
}

// MARK: Transport

private struct TransportBar: View {
    @Environment(RemixStudio.self) private var studio
    let slim: Bool
    @State private var hits = 0
    let showDetails: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            if slim { HomeButton() }
            Button { studio.togglePlay(); hits += 1 } label: {
                Image(systemName: studio.isPlaying ? "pause.fill" : "play.fill").font(.title3)
                    .frame(width: slim ? 40 : 50, height: slim ? 40 : 50).background(Color.accentColor, in: .circle).foregroundStyle(Color.onAccent)
            }
            .sensoryFeedback(.impact(weight: .heavy), trigger: hits)
            .courseSpot(.play)
            .accessibilityLabel(studio.isPlaying ? "멈추기" : "듣기")
            RecordButton().courseSpot(.record)
            Position()
            if slim { TempoStepper(); ScreenSwitch() }
            Button("되돌리기", systemImage: "arrow.uturn.backward") { studio.undo(); hits += 1 }.labelStyle(.iconOnly).disabled(!studio.canUndo)
                .frame(width: 32, height: 40)
            if slim { DetailsButton(action: showDetails) }
            SaveButton()
        }
        .padding(.horizontal, 16).padding(.vertical, slim ? 4 : 10)
        .background(.bar)
    }
}

/// Records the mix as it is heard, into an mp3.
private struct RecordButton: View {
    @Environment(RemixStudio.self) private var studio

    var body: some View {
        let on = studio.isRecording
        Button { studio.toggleRecording() } label: {
            HStack(spacing: 5) {
                Image(systemName: on ? "stop.fill" : "record.circle")
                Text(on ? Duration.seconds(studio.takeSeconds).formatted(.time(pattern: .minuteSecond)) : "녹음").monospacedDigit()
            }
            .font(.subheadline.weight(.semibold)).fixedSize()
            .frame(minWidth: 58).padding(.horizontal, 10).frame(height: 40)
            .foregroundStyle(on ? Color.onAccent : .record)
            .background(on ? Color.record : Color(.tertiarySystemFill), in: .capsule)
        }
        .disabled(studio.exportProgress != nil)
        .sensoryFeedback(.impact, trigger: on)
        .accessibilityLabel(on ? "녹음 끝내고 저장" : "녹음")
    }
}

private struct Position: View {
    @Environment(RemixStudio.self) private var studio
    @State private var dragging: Double?

    var body: some View {
        let duration = studio.plan?.duration ?? 1
        HStack(spacing: 8) {
            Text(clock(dragging ?? studio.time)).font(.caption.monospacedDigit()).foregroundStyle(Color.soft).fixedSize()
            Slider(value: Binding(get: { min(dragging ?? studio.time, duration) }, set: { dragging = $0 }), in: 0...duration) { editing in
                if !editing, let d = dragging { studio.seek(to: d); dragging = nil }
            }
            .accessibilityLabel("재생 위치")
        }
    }

    private func clock(_ t: Double) -> String { Duration.seconds(t).formatted(.time(pattern: .minuteSecond)) }
}
