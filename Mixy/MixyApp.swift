import SwiftUI

@main
struct MixyApp: App {
    @State private var studio = RemixStudio()
    var body: some Scene {
        WindowGroup {
            HomeView().environment(studio)
                #if DEBUG
                .task {
                    // For simulator runs: -songA /path -songB /path
                    let d = UserDefaults.standard
                    if let a = d.string(forKey: "songA") { studio.load(URL(filePath: a), into: .a) }
                    if let b = d.string(forKey: "songB") { studio.load(URL(filePath: b), into: .b) }
                }
                #endif
        }
    }
}
