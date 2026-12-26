import AVFoundation
import SwiftUI

struct SavedView: View {
    @Environment(RemixStudio.self) private var studio
    @Environment(\.dismiss) private var dismiss
    let url: URL, isTake: Bool

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 56)).foregroundStyle(Color.accentColor)
            VStack(spacing: 6) {
                Text(isTake ? "녹음을 저장했어요" : "리믹스를 저장했어요").font(.title2.bold())
                Text(url.deletingPathExtension().lastPathComponent).foregroundStyle(Color.soft).multilineTextAlignment(.center)
                Text("파일 앱의 Mixy › 내 리믹스에도 있어요").font(.footnote).foregroundStyle(Color.soft)
            }
            ShareLink(item: url) { Label("보내기", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity, minHeight: 32).foregroundStyle(Color.onAccent) }
                .buttonStyle(.borderedProminent)
            HStack(spacing: 32) {
                if isTake { Button("녹음 지우기", role: .destructive) { try? studio.store.delete(url); dismiss() } }
                Button("닫기") { dismiss() }
            }
        }
        .padding(24)
    }
}

struct LibraryView: View {
    @Environment(RemixStudio.self) private var studio
    @Environment(\.dismiss) private var dismiss
    @State private var files: [URL] = []
    @State private var mixes: [URL: SavedMix] = [:]
    @State private var asking: SavedMix?
    @State private var player: AVAudioPlayer?
    @State private var playing: URL?

    var body: some View {
        NavigationStack {
            List {
                ForEach(files) { url in
                    let name = url.deletingPathExtension().lastPathComponent, mix = mixes[url]
                    HStack(spacing: 12) {
                        Button { toggle(url) } label: {
                            Image(systemName: playing == url ? "stop.fill" : "play.fill").font(.subheadline)
                                .foregroundStyle(Color.onAccent).frame(width: 38, height: 38).background(Color.accentColor, in: .circle)
                        }
                        .accessibilityLabel("\(name) \(playing == url ? "멈추기" : "듣기")")
                        Button { if let mix { choose(mix) } else { toggle(url) } } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(name).foregroundStyle(Color.primary).lineLimit(2)
                                Text(mix == nil ? "듣기만 할 수 있어요" : "눌러서 이어서 만들기").font(.footnote).foregroundStyle(Color.soft)
                            }
                            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(.rect)
                        }
                        ShareLink(item: url) { Image(systemName: "square.and.arrow.up").frame(width: 40, height: 44).contentShape(.rect) }.accessibilityLabel("보내기")
                    }
                    .buttonStyle(.borderless)
                }
                .onDelete { for i in $0 { if playing == files[i] { stop() }; try? studio.store.delete(files[i]) }; reload() }
            }
            .overlay { if files.isEmpty { ContentUnavailableView("아직 저장한 리믹스가 없어요", systemImage: "music.note", description: Text("마음에 드는 리믹스를 만들고 저장을 눌러 보세요.")) } }
            .navigationTitle("내 리믹스").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink { LicensesView() } label: { Image(systemName: "info.circle") }.accessibilityLabel("오픈소스 라이선스")
                }
                ToolbarItem(placement: .topBarTrailing) { Button("완료") { dismiss() } }
            }
        }
        .confirmationDialog("하던 믹스가 있어요", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), titleVisibility: .visible, presenting: asking) { mix in
            Button("불러오기", role: .destructive) { open(mix) }
        } message: { _ in Text("불러오면 저장하지 않은 지금 믹스는 사라져요.") }
        .onAppear(perform: reload)
        .onDisappear(perform: stop)
    }

    private func reload() {
        let all = (try? FileManager.default.contentsOfDirectory(at: RemixStudio.library, includingPropertiesForKeys: [.creationDateKey])) ?? []
        func date(_ u: URL) -> Date { (try? u.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast }
        files = all.sorted { date($0) > date($1) }
        mixes = studio.store.mixes(for: files)
    }
    private func choose(_ mix: SavedMix) { if studio.isResting { asking = mix } else { open(mix) } }
    private func open(_ mix: SavedMix) { stop(); dismiss(); studio.open(mix) }
    private func stop() { player?.stop(); playing = nil }
    private func toggle(_ url: URL) {
        if playing == url { stop(); return }
        studio.pause()
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        player = try? AVAudioPlayer(contentsOf: url)
        playing = player?.play() == true ? url : nil
    }
}

extension View {
    /// Shows the saved remix or a problem.
    func savingFeedback() -> some View { modifier(SavingFeedback()) }
}

private struct SavingFeedback: ViewModifier {
    @Environment(RemixStudio.self) private var studio

    func body(content: Content) -> some View {
        content
            .sheet(item: Binding(get: { studio.exported }, set: { studio.exported = $0 })) {
                SavedView(url: $0, isTake: studio.exportedIsTake).presentationDetents([.medium, .large])
            }
            .alert("앗, 잠깐만요", isPresented: Binding(get: { studio.alert != nil }, set: { if !$0 { studio.alert = nil } })) {
                Button("확인") {}
            } message: { Text(studio.alert ?? "") }
    }
}
