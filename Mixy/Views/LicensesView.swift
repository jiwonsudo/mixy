import SwiftUI

struct LicensesView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Mixy").font(.headline)
                Text("Mixy는 MIT + No Claude 라이선스(MITNC-1.0)로 소스를 공개한 앱이에요.")
                Text("연습곡").font(.headline).padding(.top, 8)
                Text("Lost와 Come Here는 Play House가 CC0로 공개한 곡이에요. 연습에 맞게 길이와 빠르기, 파일 형식을 바꿨어요.")
                Link("Lost", destination: URL(string: "https://freemusicarchive.org/music/play-house/single/lost-6/")!)
                Link("Come Here", destination: URL(string: "https://freemusicarchive.org/music/play-house/single/come-here-1/")!)
                Link("CC0 1.0", destination: URL(string: "https://creativecommons.org/publicdomain/zero/1.0/")!)
                Text("LAME 3.100").font(.headline).padding(.top, 8)
                Text("MP3 저장에 LAME을 사용해요. LAME은 GNU LGPL을 따르며, 수정하지 않은 소스가 Mixy 소스 코드의 LAME 폴더에 함께 들어 있어요.")
                Link("lame.sourceforge.io", destination: URL(string: "https://lame.sourceforge.io")!)
                Text((try? Self.lameLicense()) ?? "").font(.caption2.monospaced()).textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
        .navigationTitle("오픈소스 라이선스").navigationBarTitleDisplayMode(.inline)
    }

    static func lameLicense() throws -> String {
        guard let url = Bundle.main.url(forResource: "LAME-LGPL", withExtension: "txt") else { throw CocoaError(.fileNoSuchFile) }
        return try String(decoding: Data(contentsOf: url), as: UTF8.self)
    }
}
