import SwiftUI

/// Colours from the first screen: the set for the whole app, and the app icon to go with it.
struct ToneView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack { ToneForm(showsWaves: true).toolbar { Button("닫기") { dismiss() } } }
    }
}

struct ToneForm: View {
    var showsWaves = false
    private let saved = SavedWaveLook()

    init(showsWaves: Bool = false) { self.showsWaves = showsWaves }

    var body: some View {
            Form {
                Section("화면 모드") { AppearancePicker() }
                if showsWaves {
                    Section("파형") {
                        NavigationLink { LookView() } label: {
                            HStack(spacing: 14) {
                                WaveSample(look: saved.look(stems: false), side: .a).frame(width: 88, height: 36)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("파형 꾸미기")
                                    Text("\(saved.colors.name), \(saved.shape.name)").font(.footnote).foregroundStyle(Color.soft)
                                }
                            }
                        }
                    }
                }
                Section("앱 아이콘") { IconRow() }
                Section { CueTonePicker() } header: { Text("색") } footer: { Text("홈의 두 동그라미와 STEM, 핫큐 색이 함께 바뀌어요.") }
            }
            .navigationTitle("꾸미기").navigationBarTitleDisplayMode(.inline)
    }
}

/// Puts the app icon in the colours of the chosen set. A button rather than automatic, because iOS shows an alert at each change.
struct IconRow: View {
    @AppStorage("cueTone") private var tone = CueTone.standard
    @State private var icon = UIApplication.shared.alternateIconName
    @State private var failed = false

    var body: some View {
        HStack(spacing: 14) {
            Image(tone.blend).resizable().scaledToFit().padding(7).frame(width: 52, height: 52)
                .background(Color(code: 0xF6F5F1), in: .rect(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Color(.separator)) }
                .accessibilityHidden(true)
            if icon == tone.icon {
                Label("홈과 같은 색이에요", systemImage: "checkmark").foregroundStyle(Color.soft)
            } else {
                Button("앱 아이콘도 \(tone.name) 색으로") { change(to: tone.icon) }
            }
        }
        .alert("아이콘을 바꾸지 못했어요", isPresented: $failed) { Button("확인") {} } message: { Text("잠시 뒤에 다시 눌러 주세요.") }
    }

    private func change(to name: String?) {
        Task {
            do { try await UIApplication.shared.setAlternateIconName(name) } catch { failed = true }
            icon = UIApplication.shared.alternateIconName
        }
    }
}
