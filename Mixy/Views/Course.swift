import SwiftUI

/// The mixing basics: one control at a time, done on the real screen.
enum CourseStep: Int, CaseIterable, Identifiable {
    case play, drumsOff, drumsOn, cue, deck, effect, seek, move, match, record, save        // performance
    case listen, leave, enter, length, feel, keep                                          // passing one song on to the next
    var id: Int { rawValue }

    var lesson: RemixStudio.Screen { rawValue < Self.listen.rawValue ? .performance : .passing }
    static func steps(_ lesson: RemixStudio.Screen) -> [CourseStep] { allCases.filter { $0.lesson == lesson } }
    var next: CourseStep? { CourseStep(rawValue: rawValue + 1).flatMap { $0.lesson == lesson ? $0 : nil } }
    var previous: CourseStep? { CourseStep(rawValue: rawValue - 1).flatMap { $0.lesson == lesson ? $0 : nil } }

    /// The one thing on screen a step is about.
    enum Spot: Hashable { case play, stem(Side, Stem), cue(Side, Int), deck(Side), effect(Side), whole(Side), lane(Side), info(Side), record, save, preview, length, feels }
    var spot: Spot {
        switch self {
        case .play: .play; case .drumsOff: .stem(.a, .drums); case .drumsOn: .stem(.b, .drums); case .cue: .cue(.a, 1); case .deck: .deck(.a)
        case .effect: .effect(.a); case .seek: .whole(.a); case .move: .lane(.a); case .match: .info(.a); case .record: .record; case .save, .keep: .save
        case .listen: .preview; case .leave: .lane(.a); case .enter: .lane(.b); case .length: .length; case .feel: .feels
        }
    }
    /// Nothing to press, only to read.
    var isReading: Bool { self == .match || self == .save || self == .keep }
    var isDragging: Bool { [.effect, .move, .leave, .enter].contains(self) }

    /// How the mix stands when a step begins: each picks up where the one before left off.
    var stems: (a: [Double], b: [Double]) {
        switch self {
        case .play, .drumsOff: ([1, 1, 1, 1], [0, 0, 0, 0])
        case .drumsOn: ([1, 1, 1, 0], [0, 0, 0, 0])
        default: ([1, 1, 1, 0], [0, 0, 0, 1])
        }
    }

    var title: String {
        switch self {
        case .play: "노래 틀기"; case .drumsOff: "소리 하나만 빼기"; case .drumsOn: "두 노래 섞기"; case .cue: "좋아하는 부분으로 점프"; case .deck: "한 곡만 멈추기"
        case .effect: "소리 느낌 바꾸기"; case .seek: "원하는 부분으로 가기"; case .move: "노래 위치 옮기기"; case .match: "숫자와 알파벳의 뜻"; case .record: "내 믹싱 녹음하기"; case .save, .keep: "파일로 저장하기"
        case .listen: "넘어가는 부분 듣기"; case .leave: "언제 넘어갈지 고르기"; case .enter: "어디부터 나올지 고르기"; case .length: "얼마나 길게 섞을지"; case .feel: "넘어가는 느낌 바꾸기"
        }
    }
    /// The word used for it elsewhere.
    var term: String {
        switch self {
        case .play: "재생"; case .drumsOff, .drumsOn: "스템"; case .cue: "핫큐"; case .deck: "덱 정지"; case .effect: "CFX"; case .seek: "곡 전체 줄"; case .move: "파형, 박자"
        case .match: "BPM, 키"; case .record: "녹음"; case .save, .keep: "mp3 저장"
        case .listen: "전환, 미리 듣기"; case .leave: "A 파형"; case .enter: "B 파형"; case .length: "마디"; case .feel: "페이드, 라이즈, 블렌드, 에코, 컷"
        }
    }

    /// What to do, and what it will change.
    var ask: (what: String, why: String) {
        switch self {
        case .play: ("▶ 버튼을 누르세요", "누르면 A 노래가 나와요.")
        case .drumsOff: ("드럼 버튼을 누르세요", "누르면 A 노래에서 쿵쿵 치는 드럼 소리만 사라져요.")
        case .drumsOn: ("이번엔 B 노래의 드럼을 누르세요", "누르면 A 노래 위에 B 노래의 드럼이 얹혀요.")
        case .cue: ("2번 버튼을 누르세요", "누르면 A 노래가 다른 부분으로 바로 건너뛰어요.")
        case .deck: ("A의 ■ 버튼을 누르세요", "누르면 A 노래만 멈추고 B는 계속 나와요.")
        case .effect: ("동그란 노브를 누른 채 아래로 끌어내리세요", "내릴수록 A 노래가 물속에서 듣는 것처럼 먹먹해져요.")
        case .seek: ("맨 위 줄에서 아무 데나 누르세요", "이 줄이 A 노래의 처음부터 끝까지예요. 누르면 A만 그 부분으로 가요.")
        case .move: ("A 파형을 옆으로 끌어보세요", "끌면 B는 그대로 있고 A 노래만 앞뒤로 움직여요.")
        case .match: ("앱이 두 노래를 알아서 맞춰요", "124는 1분에 박자가 124번 나온다는 뜻이고(BPM), E♭는 노래의 음높이예요(키). ‘기준’이 붙은 노래의 빠르기에 다른 노래를 맞춰요. 두 노래가 서로 달라도 앱이 맞춰주니 몰라도 괜찮아요.")
        case .record: ("녹음 버튼을 누르세요", "누르는 순간부터 들리는 소리가 그대로 담겨요.")
        case .save, .keep: ("다 만들면 여기서 저장해요", "리믹스 전체가 처음부터 끝까지 mp3 파일로 만들어져요.")
        case .listen: ("파란 ▶ 버튼을 누르세요", "누르면 A 노래에서 B 노래로 넘어가는 부분만 들려줘요.")
        case .leave: ("A 파형을 옆으로 끌어보세요", "네모 칸에 들어온 부분에서 B로 넘어가요. A를 어디까지 들을지 정하는 거예요.")
        case .enter: ("이번엔 B 파형을 끌어보세요", "네모 칸에 들어온 부분부터 B가 나와요. 후렴부터 시작하게 할 수도 있어요.")
        case .length: ("+ 나 − 를 누르세요", "+는 두 노래를 더 오래 섞고, −는 더 빨리 넘어가요.")
        case .feel: ("마음에 드는 느낌을 눌러보세요", "누를 때마다 A에서 B로 넘어가는 소리를 들려줘요. 여섯 가지 중 아무거나 세 개만 눌러보면 돼요.")
        }
    }
    /// What has just changed.
    func result(effect: Double) -> (what: String, why: String) {
        switch self {
        case .play: ("A 노래가 나와요", "위에 있는 그림이 노래의 소리 모양, 파형이에요.")
        case .drumsOff: ("드럼만 빠졌어요", "멜로디는 그대로죠? 보이스, 악기, 베이스도 이렇게 하나씩 껐다 켤 수 있어요.")
        case .drumsOn: ("이게 리믹스예요!", "A의 멜로디에 B의 드럼이 섞였어요. 박자는 앱이 맞춰줬어요.")
        case .cue: ("A가 점프했어요", "박자는 그대로 이어져요. 버튼을 길게 누르면 원하는 부분으로 바꿀 수 있어요.")
        case .deck: ("B의 드럼만 남았어요", "같은 버튼을 다시 누르면 A가 박자에 맞춰 들어와요.")
        case .effect: effect < 0 ? ("소리가 먹먹해졌어요", "위로 올리면 반대로 얇아져요. 두 번 톡톡 누르면 원래 소리로 돌아와요.")
            : ("소리가 얇아졌어요", "아래로 내리면 반대로 먹먹해져요. 두 번 톡톡 누르면 원래 소리로 돌아와요.")
        case .seek: ("A가 그 부분으로 갔어요", "줄 위의 세로선이 지금 나오는 곳이에요. 손가락으로 끌어서 옮겨도 돼요.")
        case .move: ("A만 움직였어요", "A와 B의 굵은 세로선이 서로 겹치면 박자가 맞는 거예요.")
        case .record: ("녹음이 끝났어요", "내 노래로 녹음하면 mp3로 저장돼요. 이번 건 연습이라 남기지 않았어요.")
        case .listen: ("A에서 B로 넘어가요", "움직이는 세로줄이 지금 듣는 곳이에요. 네모 칸 안에서 두 노래가 섞여요.")
        case .leave: ("넘어가는 때가 바뀌었어요", "박자는 앱이 맞춰주니까 듣기 좋은 곳만 고르면 돼요.")
        case .enter: ("B의 시작이 바뀌었어요", "왼쪽으로 끌면 더 뒷부분부터, 오른쪽으로 끌면 더 앞부분부터 나와요.")
        case .length: ("섞이는 길이가 바뀌었어요", "한 마디는 ‘하나 둘 셋 넷’을 한 번 세는 길이예요.")
        case .feel: ("같은 노래도 느낌이 달라지죠?", "더 눌러보고 제일 좋은 걸로 두면 돼요. 못 고르겠으면 ‘자동’을 고르세요.")
        case .match, .save, .keep: ask
        }
    }
}

/// Where the controls the course can point at are, in window coordinates.
@MainActor @Observable
final class CourseStage {
    static let shared = CourseStage()
    fileprivate var frames: [CourseStep.Spot: CGRect] = [:]
}

extension View {
    /// Lets the course point at this control.
    func courseSpot(_ spot: CourseStep.Spot) -> some View {
        onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { CourseStage.shared.frames[spot] = $0 }
    }
}

/// Everything except a rounded hole, and a second one that opens from its middle.
private struct Surround: Shape {
    var hole: CGRect, window: CGRect, open: Double
    var animatableData: AnimatablePair<CGRect.AnimatableData, Double> {
        get { .init(hole.animatableData, open) }
        set { hole.animatableData = newValue.first; open = newValue.second }
    }
    func path(in rect: CGRect) -> Path {
        let p = Path(rect).subtracting(Path(roundedRect: hole, cornerRadius: 14))
        return open > 0.01 ? p.subtracting(Path(window.insetBy(dx: 0, dy: window.height / 2 * (1 - open)))) : p
    }
}

/// Blurs the whole screen but the control to use now, which is the only one that takes touches.
struct CourseOverlay: View {
    @Environment(RemixStudio.self) private var studio
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var misses = 0
    @State private var done: CourseStep?

    var body: some View {
        if let step = studio.course {
            GeometryReader { g in
                let origin = g.frame(in: .global).origin, size = g.size
                let hole = (CourseStage.shared.frames[step.spot] ?? .zero).offsetBy(dx: -origin.x, dy: -origin.y).insetBy(dx: -6, dy: -6)
                    .intersection(CGRect(origin: .zero, size: size).insetBy(dx: 3, dy: 3))
                // Once the button is pressed the waveforms show too, to see what it did.
                let waves = (CourseStage.shared.frames[.lane(.a)] ?? .zero).union(CourseStage.shared.frames[.lane(.b)] ?? .zero).offsetBy(dx: -origin.x, dy: -origin.y)
                let shape = Surround(hole: hole, window: waves, open: done == step || !studio.courseFeels.isEmpty ? 1 : 0), touch = Surround(hole: hole, window: .zero, open: 0)
                ZStack {
                    ZStack {
                        shape.fill(.ultraThinMaterial)
                        shape.fill(.black.opacity(0.3))
                    }
                    .contentShape(step.isReading ? AnyShape(Rectangle()) : AnyShape(touch))
                    .onTapGesture { misses += 1 }
                    .accessibilityHidden(true)
                    RoundedRectangle(cornerRadius: 14).strokeBorder(Color.accentColor, lineWidth: 4)
                        .phaseAnimator(still ? [1] : [1, 0.35]) { $0.opacity($1) } animation: { _ in .easeInOut(duration: 0.6) }
                        .keyframeAnimator(initialValue: 1.0, trigger: misses) { $0.scaleEffect($1) } keyframes: { _ in
                            CubicKeyframe(1.12, duration: 0.12); CubicKeyframe(1, duration: 0.2)
                        }
                        .frame(width: hole.width, height: hole.height).position(x: hole.midX, y: hole.midY)
                        .allowsHitTesting(false).accessibilityHidden(true)
                    let spot = place(step, hole, waves, size, g.safeAreaInsets)
                    CourseCard(step: step, done: done == step).id(step)
                        .frame(maxWidth: spot.width)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: spot.alignment)
                        .padding(spot.insets)
                }
                .animation(still ? nil : .smooth(duration: 0.4), value: step)
                .animation(still ? nil : .smooth(duration: 0.4), value: done)
            }
            .ignoresSafeArea()
            .transition(.opacity)
            .onChange(of: studio.courseAchieved, initial: true) { if $1 { done = step } }
            .onChange(of: step) { done = nil }
            .sensoryFeedback(.success, trigger: done) { $1 != nil }
        }
    }
}

/// Where the card goes: next to the control, and off the waveforms where there is room.
private func place(_ step: CourseStep, _ hole: CGRect, _ waves: CGRect, _ size: CGSize, _ safe: EdgeInsets) -> (alignment: Alignment, insets: EdgeInsets, width: CGFloat) {
    let left = max(16, safe.leading), right = max(16, safe.trailing), passing = step.lesson == .passing
    let sideways = size.width > size.height
    if sideways {
        let beside = passing && step != .keep && step != .feel      // the feels are a column of their own next to the waveforms
        let target = beside ? hole.union(waves) : hole, bottom = max(14, safe.bottom)
        let vertical: VerticalAlignment = beside ? .center : .bottom
        let after = size.width - target.maxX - 14 - right, before = target.minX - 14 - left
        if after >= 300 { return (.init(horizontal: .leading, vertical: vertical), .init(top: 14, leading: target.maxX + 14, bottom: bottom, trailing: right), min(430, after)) }
        if before >= 300 { return (.init(horizontal: .trailing, vertical: vertical), .init(top: 14, leading: left, bottom: bottom, trailing: size.width - target.minX + 14), min(430, before)) }
    }
    let below = hole.maxY + (sideways ? 170 : 200) + safe.bottom < size.height     // room for the card
    let floor = [.seek, .move, .listen, .leave, .enter, .length].contains(step) ? max(hole.maxY, waves.maxY) : hole.maxY
    let side: HorizontalAlignment = hole.midX < size.width / 3 ? .leading : hole.midX > size.width * 2 / 3 ? .trailing : .center
    return (.init(horizontal: side, vertical: below ? .top : .bottom),
            .init(top: below ? floor + 14 : 0, leading: left, bottom: below ? 0 : size.height - hole.minY + 14, trailing: right), sideways && passing ? 330 : 430)
}

private struct CourseCard: View {
    @Environment(RemixStudio.self) private var studio
    let step: CourseStep, done: Bool

    var body: some View {
        let recording = step == .record && studio.isRecording
        let text = done ? step.result(effect: studio.value(Control(side: .a, part: .effect)))
            : step == .feel && !studio.courseFeels.isEmpty ? (what: "‘\(studio.settings.preset.name)’ 느낌이에요", why: "\(studio.settings.preset.about). \(RemixStudio.feelsToTry - studio.courseFeels.count)개만 더 눌러보세요.")
            : recording ? (what: "녹음 중이에요. 몇 초 뒤 다시 누르세요", why: "한 번 더 누르면 녹음이 끝나요.") : step.ask
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(CourseStep.steps(step.lesson).firstIndex(of: step)! + 1)/\(CourseStep.steps(step.lesson).count)  \(step.title)").font(.footnote.weight(.semibold)).foregroundStyle(Color.soft)
                Spacer()
                Button("그만하기", systemImage: "xmark") { studio.endCourse() }.labelStyle(.iconOnly).font(.subheadline.bold()).foregroundStyle(Color.soft)
                    .frame(width: 44, height: 32).contentShape(.rect)
            }
            Label { Text(text.what) } icon: {
                Image(systemName: done ? "checkmark.circle.fill" : step.isReading ? "info.circle.fill" : step.isDragging ? "hand.draw.fill" : "hand.tap.fill")
                    .foregroundStyle(done ? Color.good : Color.accentColor)
            }
            .font(.title3.bold())
            Text(text.why).font(.subheadline).foregroundStyle(Color.soft)
            HStack(spacing: 10) {
                if let previous = step.previous { Button("이전") { studio.showCourse(previous) }.buttonStyle(.bordered) }
                if !studio.isPlaying, ![.play, .record, .save, .listen, .keep].contains(step) { Button("소리 켜기", systemImage: "play.fill") { if step.lesson == .passing { studio.previewTransition() } else { studio.play() } }.buttonStyle(.bordered) }
                Spacer(minLength: 0)
                if let next = step.next {
                    if done || step.isReading { Button { studio.showCourse(next) } label: { Text("다음").foregroundStyle(Color.onAccent) }.buttonStyle(.borderedProminent) }
                    else if !recording { Button("넘어가기") { studio.showCourse(next) }.foregroundStyle(Color.soft) }
                } else {
                    Button { studio.finishCourse() } label: { Text("이제 내 노래로 하기").foregroundStyle(Color.onAccent) }.buttonStyle(.borderedProminent)
                }
            }
            .font(.subheadline.weight(.semibold)).padding(.top, 2)
        }
        .fixedSize(horizontal: false, vertical: true)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20))
        .shadow(color: .black.opacity(0.25), radius: 14, y: 4)
        .accessibilityElement(children: .contain)
    }
}

/// All steps, to start from the beginning or look one up again.
struct LearnView: View {
    @Environment(RemixStudio.self) private var studio
    let close: () -> Void
    @State private var asking = false

    var body: some View {
        List {
            Section {
                LessonChoice { start(CourseStep.steps($0)[0]) }.listRowInsets(.init()).listRowBackground(Color.clear).listRowSeparator(.hidden)
                Button { if studio.isReady { asking = true } else { practise() } } label: {
                    HStack(spacing: 6) { Image(systemName: "music.note"); Text("연습곡 불러와서 자유롭게 섞기") }
                        .font(.footnote.weight(.semibold)).foregroundStyle(Color.primary)
                        .padding(.horizontal, 14).padding(.vertical, 8).background(Color(.tertiarySystemFill), in: .capsule)
                        .frame(maxWidth: .infinity, minHeight: 52).contentShape(.rect)
                }
                .buttonStyle(.plain).listRowInsets(.init()).listRowBackground(Color.clear).listRowSeparator(.hidden)
                .alert("하던 믹스가 있어요", isPresented: $asking) {
                    Button("취소", role: .cancel) {}
                    Button("불러오기", role: .destructive) { practise() }
                } message: { Text("불러오면 저장하지 않은 지금 믹스는 사라져요.") }
            } header: { Text("무엇부터 배울까요?") } footer: {
                Text(studio.isReady ? "배우기는 연습용 하우스 두 곡으로 해요. 끝나면 만들던 리믹스로 그대로 돌아와요." : "연습용 하우스 두 곡이 들어 있어요. 내 노래가 없어도 돼요.")
            }
            ForEach(RemixStudio.Screen.allCases, id: \.self) { lesson in Section("\(lesson.name) · 하나만 다시 보기") {
                ForEach(CourseStep.steps(lesson)) { step in
                    Button { start(step) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(step.title).foregroundStyle(Color.primary)
                                Text(step.term).font(.footnote).foregroundStyle(Color.soft)
                            }
                            Spacer()
                            if studio.courseSeen.contains(step.rawValue) { Image(systemName: "checkmark").foregroundStyle(Color.good).accessibilityLabel("봤어요") }
                        }
                    }
                }
            } }
        }
        .disabled(studio.isLoading)
        .navigationTitle("믹싱 기초 배우기").navigationBarTitleDisplayMode(.inline)
    }

    private func start(_ step: CourseStep) { close(); studio.startCourse(at: step) }
    private func practise() { close(); studio.startPractice() }
}

/// The two ways to mix, each with its own course.
private struct LessonChoice: View {
    let choose: (RemixStudio.Screen) -> Void
    @AppStorage("cueTone") private var tone = CueTone.standard

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ForEach(RemixStudio.Screen.allCases, id: \.self) { lesson in
                Button { choose(lesson) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Image(systemName: lesson.icon).font(.title2)
                        Spacer(minLength: 6)
                        Text(lesson.name).font(.headline)
                        Text(lesson.about).font(.footnote).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        Text("\(CourseStep.steps(lesson).count)단계").font(.caption.weight(.semibold)).opacity(0.75)
                    }
                    .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .foregroundStyle(tone.ink(lesson == .passing ? Side.a : .b))
                    .background(tone.color(lesson == .passing ? Side.a : .b), in: .rect(cornerRadius: 18))
                }
                .buttonStyle(.plain)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// First launch: recommend the course, or go straight in.
struct WelcomeView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var vertical
    @AppStorage("cueTone") private var tone = CueTone.standard
    let start: (RemixStudio.Screen) -> Void

    var body: some View {
        VStack(spacing: vertical == .compact ? 14 : 24) {
            Spacer(minLength: 0)
            if vertical != .compact { Image(tone.blend).resizable().scaledToFit().frame(width: 200).accessibilityHidden(true) }
            VStack(spacing: 10) {
                Text("원하는 리믹스가 없다면\n직접 만들어요").font(.title.bold())
                Text("배우고 싶은 걸 고르세요.\n반짝이는 버튼만 따라 누르면 돼요.").foregroundStyle(Color.soft)
            }
            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            VStack(spacing: 12) {
                LessonChoice { dismiss(); start($0) }.frame(maxWidth: 560)
                Button("건너뛰기") { dismiss() }.frame(minHeight: 44)
                Text("나중에 ‘믹싱 기초 배우기’에서 언제든 볼 수 있어요.").font(.footnote).foregroundStyle(Color.soft)
            }
        }
        .padding(vertical == .compact ? 16 : 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color("Paper"))
        .interactiveDismissDisabled()
    }
}
