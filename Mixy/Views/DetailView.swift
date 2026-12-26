import SwiftUI

/// Everything the app decided automatically, visible and editable.
struct DetailView: View {
    @AppStorage("cueTone") private var tone = CueTone.standard
    @Environment(RemixStudio.self) private var studio
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var studio = studio
        NavigationStack {
            Form {
                if let a = studio.songA, let b = studio.songB, let plan = studio.plan {
                    Section("리믹스 BPM") {
                        HStack { Text("느리게"); Slider(value: $studio.settings.speed, in: 0.7...1.4).accessibilityLabel("빠르기"); Text("빠르게") }.font(.subheadline)
                        Stepper(value: Binding(get: { plan.bpm.rounded() }, set: { studio.settings.targetBPM = $0 / studio.settings.speed }), in: 50...220) {
                            LabeledContent("BPM", value: plan.bpm.formatted(.number.precision(.fractionLength(0...1))))
                        }
                        Toggle("빠르기에 따라 음높이도 바꾸기", isOn: $studio.settings.pitchFollowsSpeed)
                    }
                    Section { NavigationLink { ToneForm() } label: { Label("화면 모드와 색", systemImage: "paintpalette") }
                        NavigationLink { LookView() } label: { Label("파형 꾸미기", systemImage: "waveform") }
                        NavigationLink { LearnView { dismiss() } } label: { Label("믹싱 기초 배우기", systemImage: "graduationcap") } }
                    levels(a, .a)
                    levels(b, .b)
                    Section {
                        Toggle("두 곡의 키 자동으로 맞추기", isOn: $studio.settings.matchKeys)
                    } header: { Text("키") }
                    song(a, bpm: $studio.settings.bpmA, key: $studio.settings.keyA, semitones: $studio.settings.semitonesA, applied: plan.a.semitones)
                    song(b, bpm: $studio.settings.bpmB, key: $studio.settings.keyB, semitones: $studio.settings.semitonesB, applied: plan.b.semitones)
                    Section("박자 미세 조정") {
                        Toggle("퀀타이즈 (박자에 딱 맞추기)", isOn: Binding(get: { studio.settings.quantize }, set: { studio.setQuantize($0) }))
                        LabeledContent("밀기", value: "\(Int((studio.settings.fineNudge * 1000).rounded())) ms")
                        Slider(value: $studio.settings.fineNudge, in: -0.25...0.25, step: 0.005).accessibilityLabel("박자 미세 조정")
                    }
                    Section { Button("전부 자동으로 되돌리기") {
                        let mode = studio.settings.mode, quantize = studio.settings.quantize
                        studio.edit { $0 = RemixSettings(); $0.mode = mode; $0.quantize = quantize }
                        for side in Side.allCases { studio.suggestCues(side) }
                    } }
                }
            }
            .navigationTitle("자세히 조절").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("완료") { dismiss() } }
        }
    }

    private func levels(_ song: Song, _ side: Side) -> some View {
        Section("\(side.letter) 스템 볼륨 · \(song.title)") {
            ForEach(Stem.allCases) { stem in
                let control = Control(side: side, part: .stem(stem)), value = studio.value(control)
                HStack {
                    Text(stem.name).frame(width: 64, alignment: .leading)
                    Slider(value: Binding(get: { studio.value(control) }, set: { studio.set(control, to: $0) }), in: 0...1).tint(tone.color(stem)).accessibilityLabel(stem.name)
                    Text("\(Int((value * 100).rounded()))%").monospacedDigit().foregroundStyle(Color.soft).frame(width: 52, alignment: .trailing)
                }
            }
        }
    }

    private func song(_ song: Song, bpm: Binding<Double?>, key: Binding<MusicalKey?>, semitones: Binding<Int>, applied: Double) -> some View {
        Section {
            HStack {
                LabeledContent("원래 BPM", value: (bpm.wrappedValue ?? song.analysis.bpm).formatted(.number.precision(.fractionLength(0...1))))
                Button("½") { bpm.wrappedValue = (bpm.wrappedValue ?? song.analysis.bpm) / 2 }.disabled((bpm.wrappedValue ?? song.analysis.bpm) < 80)
                    .accessibilityLabel("BPM 절반으로")
                Button("×2") { bpm.wrappedValue = (bpm.wrappedValue ?? song.analysis.bpm) * 2 }.disabled((bpm.wrappedValue ?? song.analysis.bpm) > 110)
                    .accessibilityLabel("BPM 두 배로")
            }
            .buttonStyle(.bordered)
            Picker("원래 키", selection: Binding(get: { key.wrappedValue ?? song.analysis.key }, set: { key.wrappedValue = $0 == song.analysis.key ? nil : $0 })) {
                ForEach(MusicalKey.all, id: \.self) { Text($0.name).tag($0) }
            }
            Stepper(value: semitones, in: -12...12) {
                LabeledContent("음높이", value: applied.formatted(.number.precision(.fractionLength(0...1)).sign(strategy: .always(includingZero: false))) + " 반음")
            }
        } header: { Text(song.title) }
    }
}
