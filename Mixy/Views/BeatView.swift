import SwiftUI

/// Tempo and bars of one song: what was detected, and ways to correct it by hand or by ear.
struct BeatView: View {
    @Environment(RemixStudio.self) private var studio
    @Environment(\.dismiss) private var dismiss
    let side: Side
    @State private var taps: [Date] = []
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack {
            Form {
                if let song = side == .a ? studio.songA : studio.songB, let plan = studio.plan {
                    let shift = side == .a ? studio.settings.barShiftA : studio.settings.barShiftB, bpm = studio.bpm(side)
                    Section {
                        HStack(spacing: 10) {
                            step("minus", "1 느리게") { studio.setBPM(side, to: bpm.rounded(.up) - 1) }
                            TextField("BPM", value: Binding(get: { bpm }, set: { studio.setBPM(side, to: $0) }), format: .number.precision(.fractionLength(0...1)))
                                .font(.title.bold().monospacedDigit()).multilineTextAlignment(.center).keyboardType(.decimalPad).focused($typing)
                                .frame(maxWidth: .infinity, minHeight: 48).background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 12))
                                .accessibilityLabel("이 노래의 BPM")
                                .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { note in
                                    // Typing replaces the number.
                                    DispatchQueue.main.async { (note.object as? UITextField)?.selectAll(nil) }
                                }
                            step("plus", "1 빠르게") { studio.setBPM(side, to: bpm.rounded(.down) + 1) }
                        }
                        HStack(spacing: 10) {
                            wide("절반") { studio.setBPM(side, to: bpm / 2) }.disabled(bpm / 2 < RemixStudio.tempi.lowerBound)
                            wide("두 배") { studio.setBPM(side, to: bpm * 2) }.disabled(bpm * 2 > RemixStudio.tempi.upperBound)
                            wide("자동 \(song.analysis.bpm.formatted(.number.precision(.fractionLength(0...1))))") { studio.setBPM(side, to: nil) }.disabled(bpm == song.analysis.bpm)
                        }
                        Button { tap(plan) } label: {
                            Label(taps.count < 2 ? "박자에 맞춰 두드려서 찾기" : taps.count < 5 ? "계속 두드리세요 (\(taps.count)/5)" : "찾았어요. 더 두드리면 정확해져요", systemImage: "hand.tap")
                                .frame(maxWidth: .infinity, minHeight: 40)
                        }
                        .sensoryFeedback(.impact(weight: .medium), trigger: taps)
                    } header: { Text("이 노래의 BPM") } footer: {
                        Text("숫자를 눌러 직접 써도 돼요. 노래의 박자선이 소리와 점점 어긋날 때 고치세요.")
                    }
                    Section {
                        Stepper(value: Binding(get: { plan.bpm.rounded() }, set: { studio.setRemixBPM(to: $0) }), in: 50...220) {
                            LabeledContent("리믹스 BPM", value: plan.bpm.formatted(.number.precision(.fractionLength(0...1))))
                        }
                        if studio.tempoBase == nil {
                            Button("노래 빠르기에 맞추기", systemImage: "arrow.counterclockwise") { studio.setRemixBPM(to: nil) }
                        }
                    } footer: {
                        Text(studio.tempoBase.map { "지금은 \($0.letter) 노래의 빠르기에 두 노래를 맞췄어요. 올리면 전체가 빨라져요." } ?? "직접 고른 빠르기에 두 노래를 맞췄어요.")
                    }
                    Section("마디의 첫 박") {
                        Button("재생선 위치를 첫 박으로", systemImage: "1.circle") { studio.setDownbeatHere(side) }
                        Stepper("한 박씩 옮기기") { move(shift + 1) } onDecrement: { move(shift - 1) }
                        if shift % 4 != 0 { Button("자동으로 되돌리기", systemImage: "arrow.counterclockwise") { move(0) } }
                    }
                    if studio.hasPerformance(side) {
                        Section { Button("이 곡의 점프와 정지 지우기", systemImage: "eraser", role: .destructive) { studio.edit { $0.clearPerformance(side) } } }
                    }
                }
            }
            .buttonStyle(.borderless)
            .navigationTitle("\(side.letter) 박자 고치기").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("완료") { typing = false; dismiss() } }
                ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("입력") { typing = false } }
            }
        }
        // The waveforms stay in sight and in reach.
        .presentationDetents([.fraction(0.62), .large]).presentationBackgroundInteraction(.enabled(upThrough: .fraction(0.62)))
        .presentationBackground(Color(.systemGroupedBackground))
    }

    private func step(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.headline).frame(width: 52, height: 48).background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 12)) }
            .buttonRepeatBehavior(.enabled).accessibilityLabel(label)
    }
    private func wide(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).font(.subheadline.weight(.medium)).frame(maxWidth: .infinity, minHeight: 40).background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 10)) }
    }

    private func tap(_ plan: RemixPlan) {
        let now = Date()
        if let last = taps.last, now.timeIntervalSince(last) > 2 { taps = [] }
        taps.append(now)
        guard taps.count >= 5, let first = taps.first else { return }
        // What is heard runs at the remix's speed, so the song's own tempo is slower or faster by its rate.
        let heard = 60 * Double(taps.count - 1) / now.timeIntervalSince(first)
        studio.setBPM(side, to: (heard / (studio.isPlaying ? (side == .a ? plan.a : plan.b).rate : 1)).rounded())
    }

    private func move(_ beats: Int) { studio.edit { if side == .a { $0.barShiftA = beats % 4 } else { $0.barShiftB = beats % 4 } } }
}
