import SwiftUI

struct HomeView: View {
    @Environment(RemixStudio.self) private var studio
    @State private var picking: Side?
    @State private var showDetails = false
    @State private var showLibrary = false
    @State private var showLearn = false
    @State private var starting = true
    @AppStorage("welcomed") private var welcomed = false

    var body: some View {
        NavigationStack {
            Group {
                if studio.isOpen, studio.screen == .passing {
                    PassingView(pick: { picking = $0 }, showLearn: { showLearn = true })
                } else if studio.isOpen {
                    MixerView(pick: { picking = $0 }, showDetails: { showDetails = true })
                } else {
                    StartView(pick: { picking = $0 }, showLibrary: { showLibrary = true }, showLearn: { showLearn = true })
                }
            }
            .background(Color("Paper"))
            .toolbar(.hidden, for: .navigationBar)
        }
        .overlay { CourseOverlay() }
        .accessibilityHidden(starting)
        .overlay { if starting { SplashView { starting = false } } }
        .fileImporter(isPresented: Binding(get: { picking != nil }, set: { if !$0 { picking = nil } }), allowedContentTypes: [.audio]) { [picking] result in
            if let picking, case .success(let url) = result { studio.load(url, into: picking) }
        }
        .sheet(isPresented: $showDetails) { DetailView() }
        .sheet(isPresented: $showLibrary) { LibraryView() }
        .sheet(isPresented: $showLearn) {
            NavigationStack { LearnView { showLearn = false }.toolbar { Button("닫기") { showLearn = false } } }
        }
        .sheet(isPresented: Binding(get: { !welcomed && !starting }, set: { if !$0 { welcomed = true } })) { WelcomeView { studio.startCourse(at: CourseStep.steps($0)[0]) } }
        .savingFeedback()
        .background { AppearanceSetter().accessibilityHidden(true) }
    }
}

extension URL: @retroactive Identifiable { public var id: String { absoluteString } }
