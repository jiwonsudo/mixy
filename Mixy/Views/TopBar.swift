import SwiftUI

/// One slim row above the waveforms: home, the two modes, and the tempo of the whole remix.
struct TopBar: View {
    @Environment(RemixStudio.self) private var studio
    var showDetails: (() -> Void)?

    var body: some View {
        HStack(spacing: 4) {
            HomeButton()
            ScreenSwitch()
            Spacer(minLength: 0)
            TempoStepper()
            if let showDetails { DetailsButton(action: showDetails) }
        }
        .padding(.leading, 8).padding(.trailing, showDetails == nil ? 16 : 8)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

struct HomeButton: View {
    @Environment(RemixStudio.self) private var studio
    var body: some View {
        Button { studio.goHome() } label: { Image(systemName: "house").font(.subheadline.weight(.semibold)).frame(width: 36, height: 40).contentShape(.rect) }
            .foregroundStyle(Color.primary).disabled(studio.exportProgress != nil).accessibilityLabel("홈으로")
    }
}

struct DetailsButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) { Image(systemName: "slider.horizontal.3").font(.subheadline.weight(.semibold)).frame(width: 36, height: 40).contentShape(.rect) }
            .foregroundStyle(Color.primary).accessibilityLabel("자세히 조절")
    }
}

/// Two words, the current one dark.
struct ScreenSwitch: View {
    @Environment(RemixStudio.self) private var studio
    var body: some View {
        HStack(spacing: 0) {
            ForEach([RemixStudio.Screen.passing, .performance], id: \.self) { screen in
                let on = studio.screen == screen
                Button { studio.show(screen) } label: {
                    Text(screen.name).font(.footnote.weight(on ? .bold : .medium)).foregroundStyle(on ? Color.primary : Color.soft)
                        .padding(.horizontal, 5).frame(height: 40).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .fixedSize().disabled(studio.exportProgress != nil).sensoryFeedback(.selection, trigger: studio.screen)
    }
}

/// Makes the mp3; while that runs, shows how far it is and stops it.
struct SaveButton: View {
    @Environment(RemixStudio.self) private var studio
    var body: some View {
        let progress = studio.exportProgress
        Button { if progress == nil { studio.export() } else { studio.cancelExport() } } label: {
            VStack(spacing: 1) {
                Image(systemName: progress == nil ? "square.and.arrow.down" : "xmark").font(.subheadline.weight(.semibold)).frame(height: 20)
                Text(progress.map { "\(Int($0 * 100))%" } ?? "저장").font(.caption2.weight(.medium)).monospacedDigit()
            }
            .frame(width: 38, height: 40).contentShape(.rect)
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .courseSpot(.save).accessibilityLabel(progress.map { "저장 취소, \(Int($0 * 100))%" } ?? "mp3 저장")
    }
}
