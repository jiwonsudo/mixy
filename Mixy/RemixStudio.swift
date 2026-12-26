import AVFoundation
import Observation
import UIKit

/// Everything the screens show and do.
@MainActor @Observable
final class RemixStudio {
    /// Setting only how one song passes to the next, or playing both like a DJ.
    enum Screen: String, CaseIterable { case passing, performance }
    enum Slot { case empty, loading(title: String, message: String, progress: Double), ready(Song), failed(String) }

    private(set) var slotA = Slot.empty
    private(set) var slotB = Slot.empty
    private(set) var screen = Screen(rawValue: UserDefaults.standard.string(forKey: "screen") ?? "") ?? .passing
    private(set) var isOpen = false             // the mixing screen shows; a moment after both songs are ready
    var settings = RemixSettings() { didSet { if settings != oldValue { settingsChanged() } } }
    private(set) var isResting = false          // back on the home screen with a mix to go on with
    private(set) var isPlaying = false
    private(set) var time = 0.0
    private(set) var exportProgress: Double?
    var exported: URL?
    private(set) var isRecording = false        // changes on the decks then apply from the playhead on
    private(set) var takeSeconds = 0
    private(set) var exportedIsTake = false
    private(set) var takes = 0
    private(set) var deckMoves = 0
    private(set) var course: CourseStep?
    private(set) var courseSeen = Set(UserDefaults.standard.array(forKey: "lessonsSeen") as? [Int] ?? [])
    var canUndo: Bool { !undoStack.isEmpty }
    var alert: String?

    private var graph: RemixGraph?
    private var loads: [Side: Task<Void, Never>] = [:]
    private var ticker: Timer?
    private var undoStack: [RemixSettings] = []
    private var lastEdit = Date.distantPast
    private var lastMove: [Control: (beat: Double, date: Date)] = [:]
    private var rebuild: Task<Void, Never>?
    private var exporting: Task<Void, Never>?
    private var take: TakeRecorder?
    private var parked: RemixSettings?              // of the other screen
    private var previewEnd: Double?
    private var reopening: SavedMix?
    let store: MixStore
    private var beforeCourse: (screen: Screen, a: Slot, b: Slot, settings: RemixSettings, undo: [RemixSettings], time: Double)?
    private var courseTask: Task<Void, Never>?
    private var practice: (a: Song, b: Song)?      // kept, so that coming back is instant
    private var courseBase = RemixSettings()
    private var courseDeckMoves = 0
    private var courseTakes = 0
    private(set) var courseFeels = Set<Transition.Preset>()      // tried in this step
    static let feelsToTry = 3

    init(store: MixStore = .shared) {
        self.store = store
        try? FileManager.default.removeItem(at: FileManager.default.temporaryDirectory.appending(path: "songs"))
        let center = NotificationCenter.default
        settings = fresh(screen)
        center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.pause() }
        }
        center.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] note in
            let engine = note.object as? AVAudioEngine
            MainActor.assumeIsolated { if let self, engine === self.graph?.engine { self.pause() } }
        }
    }

    // MARK: Songs

    var songA: Song? { if case .ready(let s) = slotA { s } else { nil } }
    var songB: Song? { if case .ready(let s) = slotB { s } else { nil } }
    var isReady: Bool { songA != nil && songB != nil }
    var isLoading: Bool {
        for case .loading in [slotA, slotB] { return true }
        return false
    }
    var plan: RemixPlan? {
        guard let a = songA, let b = songB else { return nil }
        return RemixPlan(a: a.analysis, b: b.analysis, settings: settings)
    }

    /// Time to see and feel that both songs are done.
    static let readyPause = Duration.seconds(1)

    func slot(_ side: Side) -> Slot { side == .a ? slotA : slotB }
    private func set(_ side: Side, _ slot: Slot) { if side == .a { slotA = slot } else { slotB = slot } }

    /// The mix stays as it is, to go on with later.
    func goHome() {
        guard isOpen, course == nil else { return }
        pause()
        isOpen = false; isResting = true
    }
    func resume() {
        guard isResting, isReady else { return }
        isResting = false; isOpen = true
    }

    func load(_ url: URL, into side: Side) {
        endCourse()
        isResting = false
        if reopening != nil { reopening = nil; for other in Side.allCases where other != side { cancelLoad(other) } }
        loads[side]?.cancel()
        stop()
        isOpen = false
        graph = nil
        settings = fresh(screen); parked = nil
        for other in Side.allCases where other != side { suggestCues(other) }
        undoStack = []
        prepare(url, into: side)
    }

    private func cancelLoad(_ side: Side) {
        loads[side]?.cancel()
        if case .loading = slot(side) { set(side, .empty) }
    }

    /// Goes on with a saved remix, with everything as it was.
    func open(_ mix: SavedMix) {
        guard exportProgress == nil else { return }
        endCourse()
        stop()
        graph = nil
        isOpen = false; isResting = false
        let had = [songA, songB].compactMap { $0 }
        for side in Side.allCases { loads[side]?.cancel() }
        reopening = mix
        for (side, source) in [(Side.a, mix.a), (.b, mix.b)] {
            // Still here from before: nothing to prepare.
            if let song = had.first(where: { $0.title == source.title && $0.analysis == source.analysis }) { set(side, .ready(song)) }
            else { prepare(store.url(of: source), into: side, as: source) }
        }
        if isReady { restore(mix); isOpen = true }
    }

    private func restore(_ mix: SavedMix) {
        reopening = nil
        screen = mix.isPassing ? .passing : .performance
        UserDefaults.standard.set(screen.rawValue, forKey: "screen")
        settings = mix.settings; parked = mix.other
        undoStack = []
        time = 0
    }

    private func prepare(_ url: URL, into side: Side, as saved: SavedMix.Source? = nil) {
        let name = saved?.title ?? url.deletingPathExtension().lastPathComponent
        set(side, .loading(title: name, message: "노래를 여는 중", progress: 0))
        loads[side] = Task {
            do {
                let song = try await Song.prepare(url, as: saved) { step in
                    Task { @MainActor in
                        guard case .loading(_, _, let old) = self.slot(side) else { return }
                        switch step {
                        case .reading: break
                        case .splitting(let p): if p == 0 || p - old > 0.01 { self.set(side, .loading(title: name, message: "목소리와 반주를 나누는 중", progress: p)) }
                        case .listening: self.set(side, .loading(title: name, message: "박자와 키를 듣는 중", progress: 1))
                        }
                    }
                }
                guard !Task.isCancelled else { return }
                set(side, .ready(song))
                if reopening == nil { suggestCues(side) }
                guard isReady else { return }
                if let reopening { restore(reopening) }
                try? await Task.sleep(for: Self.readyPause)
                if !Task.isCancelled, isReady, beforeCourse == nil { isOpen = true }
            } catch {
                guard !Task.isCancelled else { return }
                set(side, .failed((error as? MixyError ?? .unreadable).localizedDescription))
            }
        }
    }

    /// Hot cues start out where the song changes most: a verse, a chorus, a drop.
    func suggestCues(_ side: Side) {
        guard let song = side == .a ? songA : songB else { return }
        settings[cues: side] = (0..<4).map { $0 < song.analysis.sections.count ? song.analysis.sections[$0] : nil }
    }

    // MARK: Screens

    private func fresh(_ screen: Screen) -> RemixSettings {
        var s = RemixSettings()
        s.mode = screen == .passing ? .join : .decks
        s.quantize = !UserDefaults.standard.bool(forKey: Self.freeKey(screen))
        return s
    }

    /// Each screen keeps its own mix; corrections to the songs hold for both.
    func show(_ new: Screen) {
        guard new != screen, exportProgress == nil else { return }
        stop()
        graph = nil
        var next = parked ?? fresh(new)
        (next.bpmA, next.bpmB, next.keyA, next.keyB) = (settings.bpmA, settings.bpmB, settings.keyA, settings.keyB)
        (next.barShiftA, next.barShiftB, next.cuesA, next.cuesB) = (settings.barShiftA, settings.barShiftB, settings.cuesA, settings.cuesB)
        parked = settings
        settings = next
        undoStack = []
        screen = new
        UserDefaults.standard.set(new.rawValue, forKey: "screen")
    }

    /// Plays just the passage from one song to the other, with a little before and after.
    func previewTransition() {
        guard let plan, let fade = plan.a.fadeOut else { return }
        let around = 480 / plan.bpm     // two bars
        time = max(0, fade.lowerBound - around)
        previewEnd = min(plan.duration, fade.upperBound + around)
        play()
    }
    var isPreviewing: Bool { previewEnd != nil }

    /// The part of a song that is in the passage, in song seconds.
    func passage(_ side: Side) -> ClosedRange<Double>? {
        guard let plan, let fade = plan.a.fadeOut else { return nil }
        let track = side == .a ? plan.a : plan.b, from = track.source(at: fade.lowerBound)
        return from...max(from, track.source(at: fade.upperBound))
    }

    /// Moves the passage in one of the songs, and remembers where it really landed: inside the song, and with quantize on a bar line.
    func putPassage(_ side: Side, at seconds: Double) {
        func put(_ to: Double) { edit { if side == .a { $0.exit = to } else { $0.entry = to } } }
        put(max(0, seconds))
        if let landed = passage(side) { put(landed.lowerBound) }
    }

    /// Changes one thing about the passage, keeping the rest of what is there.
    func shape(_ change: (inout Transition) -> Void) {
        guard var how = plan?.a.transition else { return }
        change(&how)
        how.stems = nil         // kept on their own, so that turning them off brings back what was there
        edit { $0.custom = how }
    }

    /// A ready-made passage, played at once so that it can be judged by ear.
    func choose(_ preset: Transition.Preset) {
        edit { $0.preset = preset; $0.custom = nil }
        if course == .feel { courseFeels.insert(preset) }
        previewTransition()
    }

    /// The preset in use; another length does not make it a different one.
    var chosenPreset: Transition.Preset? {
        guard var custom = settings.custom else { return settings.preset }
        guard let a = songA, let b = songB else { return nil }
        let own = settings.preset.transition(from: a.analysis, to: b.analysis)
        custom.bars = own.bars
        return custom == own ? settings.preset : nil
    }

    func playFromStart() { previewEnd = nil; time = 0; play() }

    // MARK: Playback

    /// Moment being heard, finer than `time`, for smooth drawing.
    var liveTime: Double { isPlaying ? max(0, graph?.time ?? time) : time }

    func togglePlay() { isPlaying ? pause() : play() }

    func play() {
        guard let a = songA, let b = songB, let plan else { return }
        rebuild?.cancel()
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback)
            try AVAudioSession.sharedInstance().setActive(true)
            if graph == nil { graph = RemixGraph(a: a, b: b, plan: plan, settings: settings) }
            if time >= plan.duration - 0.1 { time = 0 }
            graph!.engine.pause()
            graph!.seek(to: time, plan: plan, settings: settings)
            try graph!.engine.start()
            isPlaying = true
            UIApplication.shared.isIdleTimerDisabled = true
            ticker?.invalidate()
            ticker = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
        } catch {
            alert = "소리를 재생하지 못했어요. 다른 앱의 통화나 녹음이 켜져 있는지 확인해 주세요."
            pause()
        }
    }

    func pause() {
        graph?.engine.pause()
        ticker?.invalidate()
        isPlaying = false
        previewEnd = nil
        UIApplication.shared.isIdleTimerDisabled = false
        finishTake()
    }

    private func stop() { pause(); time = 0 }

    func seek(to t: Double) {
        time = max(0, min(t, plan?.duration ?? 0))
        if isPlaying { play() }
    }

    private func tick() {
        guard isPlaying, let graph else { return }
        let now = max(0, graph.time)
        graph.updateEffects(at: now)
        if let take, Int(take.seconds) != takeSeconds { takeSeconds = Int(take.seconds) }
        if abs(now - time) >= 0.08 { time = now }       // the screen needs this less often
        if let previewEnd, now >= previewEnd { return pause() }
        guard now >= graph.plan.duration else { return }
        let loops = course != nil && !isRecording       // the course must not fall silent
        stop()
        if loops { play() }
    }

    private func settingsChanged() {
        guard let graph, let plan else { return }
        graph.apply(settings, plan: plan)
        guard plan.layout != graph.plan.layout else { return }
        // Timing or pitch moved: restart from the same musical spot once the finger settles.
        rebuild?.cancel()
        rebuild = Task {
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled, let plan = self.plan, let graph = self.graph else { return }
            if isPlaying, previewEnd != nil { return previewTransition() }      // the passage itself changed
            time = min(time * graph.plan.bpm / plan.bpm, plan.duration)
            if isPlaying { play() }
        }
    }

    // MARK: Mixing

    /// Value of a control at the moment being heard, recorded changes included.
    func value(_ c: Control) -> Double {
        guard let plan else { return settings.start[c.side][c.part] }
        return DeckCurve(settings, side: c.side, bpm: plan.bpm).state(at: time)[c.part]
    }

    func set(_ c: Control, to value: Double) {
        guard let plan else { return }
        remember()
        if isRecording {
            let beat = liveTime * plan.bpm / 60
            var since: Double?
            if let last = lastMove[c], last.beat <= beat, Date().timeIntervalSince(last.date) < 0.3 { since = last.beat }
            settings.record(c, value, at: beat, since: since)
            lastMove[c] = (beat, Date())
        } else {
            settings.set(c, to: value)
        }
    }

    // MARK: Decks

    func isRunning(_ side: Side) -> Bool { value(Control(side: side, part: .running)) > 0.5 }

    /// A deck's own play/stop button. A stopped deck stands still and goes on from there, on the nearest beat.
    func toggleDeck(_ side: Side) {
        guard plan != nil else { return }
        let other: Side = side == .a ? .b : .a
        if isPlaying {
            if !isRunning(side) { return edit { self.start(side, in: &$0) } }
            // Nothing would be left to hear.
            if !isRunning(other) || position(other) >= (other == .a ? songA : songB)!.analysis.duration { return pause() }
            let beat = performBeat
            edit { $0.perform(side, at: beat, running: false, keepingLater: isRecording) }
        } else {
            // Nothing sounds yet: this deck starts alone and the other waits for its own button.
            if let plan, time >= plan.duration - 0.1 { time = 0 }
            let beat = performBeat, otherRuns = isRunning(other), runs = isRunning(side)
            if otherRuns || !runs {
                edit {
                    if otherRuns { $0.perform(other, at: beat, running: false, keepingLater: isRecording) }
                    if !runs { self.start(side, in: &$0) }
                }
            }
            play()
        }
    }

    private func start(_ side: Side, in s: inout RemixSettings) {
        s.perform(side, at: performBeat, running: true, shift: shift(side, to: position(side)), keepingLater: isRecording)
    }

    private var performBeat: Double { liveTime * (plan?.bpm ?? 120) / 60 }

    /// Where in its song a deck is, or waits.
    func position(_ side: Side) -> Double {
        guard let plan else { return 0 }
        return max(0, (side == .a ? plan.a : plan.b).place(DeckCurve(settings, side: side, bpm: plan.bpm), at: liveTime))
    }

    /// How far a deck has to jump to be at `source` now. With quantize it lands within half a beat of it, in time
    /// with the other deck if that one is going.
    private func shift(_ side: Side, to source: Double) -> Double {
        guard let plan else { return 0 }
        let (track, other) = side == .a ? (plan.a, plan.b) : (plan.b, plan.a), now = liveTime, x = source - track.laidOut(at: now)
        guard settings.quantize, isRunning(side == .a ? .b : .a) else { return x }
        let step = 60 * track.rate / plan.bpm, off = (other.jump(at: now)?.shift ?? 0) / (60 * other.rate / plan.bpm), late = off - off.rounded()
        return ((x / step - late).rounded() + late) * step
    }

    /// Jumps to a hot cue, or sets it here if it is empty.
    func hotCue(_ side: Side, _ i: Int) {
        guard let cue = settings[cues: side][i] else { return setCue(side, i) }
        if let plan, !isPlaying, time >= plan.duration - 0.1 { time = 0 }
        edit { $0.perform(side, at: performBeat, running: true, shift: shift(side, to: cue), keepingLater: isRecording) }
        if !isPlaying { play() }
    }

    /// Takes one deck to another part of its song; the other goes on as it is.
    func moveDeck(_ side: Side, to source: Double) {
        guard let plan, let song = side == .a ? songA : songB else { return }
        if !isPlaying, time >= plan.duration - 0.1 { time = 0 }
        let runs = isRunning(side), to = min(song.analysis.duration, max(0, source))
        deckMoves += 1
        edit { $0.perform(side, at: performBeat, running: runs, shift: shift(side, to: to), keepingLater: isRecording) }
    }

    /// On, what is done by hand lands on the beat. Kept for the next mix on this screen.
    func setQuantize(_ on: Bool) {
        let from = passage(.a)?.lowerBound, into = passage(.b)?.lowerBound
        edit {
            $0.quantize = on
            if !on, let from, let into { $0.exit = from; $0.entry = into }      // where they are now, not where they would be without rounding
        }
        if course == nil { UserDefaults.standard.set(!on, forKey: Self.freeKey(screen)) }
    }
    static func freeKey(_ screen: Screen) -> String { "free." + screen.rawValue }

    func setCue(_ side: Side, _ i: Int) {
        guard let plan else { return }
        let track = side == .a ? plan.a : plan.b, beat = 60 * track.rate / plan.bpm, now = position(side)
        let snapped = track.downbeat + ((now - track.downbeat) / beat).rounded() * beat
        edit { $0[cues: side][i] = settings.quantize ? max(0, snapped) : now }
    }

    func hasPerformance(_ side: Side) -> Bool {
        settings.jumps.contains { $0.side == side } || settings.start[side].running < 1 || settings.moves.contains { $0.control == Control(side: side, part: .running) }
    }

    /// Makes the beat nearest the playhead the first of a bar; the songs line up again from there.
    func setDownbeatHere(_ side: Side) {
        guard let plan else { return }
        let track = side == .a ? plan.a : plan.b, beat = 60 * track.rate / plan.bpm
        let beats = Int(((position(side) - track.downbeat) / beat).rounded())
        edit { if side == .a { $0.barShiftA = ($0.barShiftA + beats) % 4 } else { $0.barShiftB = ($0.barShiftB + beats) % 4 } }
    }

    static let tempi = 40.0...240.0

    /// A song's own tempo, as detected or as corrected by hand.
    func bpm(_ side: Side) -> Double {
        (side == .a ? settings.bpmA ?? songA?.analysis.bpm : settings.bpmB ?? songB?.analysis.bpm) ?? 120
    }
    /// The song whose tempo the whole remix has; nil once another tempo was chosen by hand.
    var tempoBase: Side? {
        settings.targetBPM == nil && settings.speed == 1 ? settings.tempoFrom : nil
    }
    /// Takes the tempo from this song, or from the other one if it is taken from this one already.
    func switchTempoBase(_ side: Side) {
        let new: Side = tempoBase == side ? (side == .a ? .b : .a) : side
        edit { $0.base = new; $0.targetBPM = nil; $0.speed = 1 }
    }
    /// Tempo of the whole remix; nil goes back to the song it is taken from.
    func setRemixBPM(to value: Double?) {
        edit {
            if let value { $0.targetBPM = min(220, max(50, value)) / $0.speed } else { $0.targetBPM = nil; $0.speed = 1 }
        }
    }
    /// To the next whole number up or down.
    func stepRemixBPM(_ by: Double) {
        guard let bpm = plan?.bpm else { return }
        let near = (bpm * 100).rounded() / 100      // 127.9999 is 128
        setRemixBPM(to: by > 0 ? near.rounded(.down) + by : near.rounded(.up) + by)
    }
    /// The tempo a song is heard at in the remix.
    func heardBPM(_ side: Side) -> Double {
        bpm(side) * (plan.map { side == .a ? $0.a.rate : $0.b.rate } ?? 1)
    }

    /// Corrects it; nil goes back to what was detected.
    func setBPM(_ side: Side, to value: Double?) {
        let new = value.map { min(Self.tempi.upperBound, max(Self.tempi.lowerBound, $0)) }
        guard new != (side == .a ? settings.bpmA : settings.bpmB) else { return }
        edit { if side == .a { $0.bpmA = new } else { $0.bpmB = new } }
    }

    /// Any other change that should be undoable.
    func edit(_ change: (inout RemixSettings) -> Void) {
        remember()
        var new = settings      // a copy, so that `change` can read the current settings
        change(&new)
        settings = new
    }

    /// Turning a knob is many small changes but one step back.
    private func remember() {
        if Date().timeIntervalSince(lastEdit) > 0.7 { undoStack.append(settings); if undoStack.count > 50 { undoStack.removeFirst() } }
        lastEdit = Date()
    }

    func undo() {
        guard let last = undoStack.popLast() else { return }
        lastEdit = .distantPast
        settings = last
    }

    // MARK: Recording

    /// Records what is heard. Pausing, or the end of the remix, finishes the take too.
    func toggleRecording() { isRecording ? pause() : startTake() }

    private func startTake() {
        guard let a = songA, let b = songB, let plan, exportProgress == nil, !refusesPractice() else { return }
        do {
            let mode = settings.mode
            let take = try TakeRecorder(url: Self.freeURL(name: "녹음 " + Self.name(a: a.title, b: b.title, mode: mode)))
            if graph == nil { graph = RemixGraph(a: a, b: b, plan: plan, settings: settings) }
            graph!.listen { take.add($0) }
            self.take = take
            takeSeconds = 0
            isRecording = true
            if !isPlaying { play() }
        } catch { alert = MixyError.render.localizedDescription }
    }

    private func finishTake() {
        guard let take else { return }
        graph?.stopListening()
        self.take = nil
        isRecording = false
        let practising = course != nil, mix = practising ? nil : mixToKeep()
        Task {
            do {
                if try await Task.detached(operation: { try take.finish() }).value {
                    takes += 1
                    if practising { try? FileManager.default.removeItem(at: take.url); return }
                    if let mix { await Self.keep(mix, for: take.url, in: store) }
                    exportedIsTake = true
                    exported = take.url
                } else { alert = "녹음이 너무 짧아서 저장하지 않았어요." }
            } catch { alert = MixyError.render.localizedDescription }
        }
    }

    // MARK: Course

    /// Runs on two practice songs, so that every step sounds the way it says. What was there comes back at the end.
    func startCourse(at step: CourseStep) { withPractice(on: step.lesson) { self.beginCourse(step) } }

    /// The practice songs to mix freely, in place of what was there.
    func startPractice() {
        withPractice(on: screen) {
            self.beforeCourse = nil
            @MainActor func start(_ screen: Screen) -> RemixSettings {
                var s = self.fresh(screen)
                s.matchKeys = false         // they go together as they are
                return s
            }
            self.settings = start(self.screen)
            self.parked = start(self.screen == .passing ? .performance : .passing)
            for side in Side.allCases { self.suggestCues(side) }
            self.undoStack = []
            self.time = 0
            self.isOpen = true
        }
    }

    /// A mix with a practice song in it is only for trying things out: it does not become a file.
    var isPractice: Bool {
        guard let practice else { return false }
        return [songA, songB].contains { $0 === practice.a || $0 === practice.b }
    }
    private func refusesPractice() -> Bool {
        guard course == nil, isPractice else { return false }
        alert = "연습곡으로 만든 건 저장되지 않아요. 내 노래로 바꾸면 mp3로 저장할 수 있어요."
        return true
    }

    /// Puts the practice songs in and goes on once they are ready; if that fails, what was there comes back.
    private func withPractice(on screen: Screen, _ begin: @escaping @MainActor () -> Void) {
        guard !isLoading, exportProgress == nil else { return }
        endCourse()
        pause()
        isResting = false
        beforeCourse = (self.screen, slotA, slotB, settings, undoStack, time)
        graph = nil
        self.screen = screen
        if let practice { slotA = .ready(practice.a); slotB = .ready(practice.b); return begin() }
        isOpen = false
        let names = ["Lost", "Come Here"]
        for (side, name) in zip(Side.allCases, names) { set(side, .loading(title: name, message: "연습곡을 준비하는 중", progress: 0)) }
        courseTask = Task {
            do {
                @Sendable func prepare(_ side: Side, _ name: String, _ parts: [Int]) async throws -> Song {
                    guard let url = Bundle.main.url(forResource: name, withExtension: "m4a") else { throw MixyError.unreadable }
                    return try await Song.prepare(url, partsAt: parts) { step in
                        let p: Double
                        switch step { case .reading: return; case .splitting(let x): p = x; case .listening: p = 1 }
                        Task { @MainActor in
                            guard self.course == nil, self.beforeCourse != nil, case .loading(_, _, let old) = self.slot(side), p == 1 || p - old > 0.01 else { return }
                            self.set(side, .loading(title: name, message: "연습곡을 준비하는 중", progress: p))
                        }
                    }
                }
                async let a = prepare(.a, names[0], [4, 12, 24]), b = prepare(.b, names[1], [8, 24, 32])
                let songs = try await (a: a, b: b)
                guard !Task.isCancelled else { return }
                practice = songs
                slotA = .ready(songs.a); slotB = .ready(songs.b)
                try await Task.sleep(for: Self.readyPause)
                begin()
            } catch {
                guard !Task.isCancelled else { return }
                endCourse()
                alert = "연습곡을 준비하지 못했어요. 저장 공간을 확인해 주세요."
            }
        }
    }

    private func beginCourse(_ step: CourseStep) {
        isOpen = true
        settings = RemixSettings()
        for side in Side.allCases { suggestCues(side) }
        time = 0
        showCourse(step)
    }

    /// Every step starts from its own fixed mix, whatever was pressed before.
    func showCourse(_ step: CourseStep) {
        if step.previous == nil || isRecording { pause() }
        var base = RemixSettings()
        base.mode = step.lesson == .passing ? .join : .voiceB         // voiceB: A from its very first bar
        (base.cuesA, base.cuesB) = (settings.cuesA, settings.cuesB)
        base.matchKeys = false          // the practice songs go together as they are
        if step.lesson == .performance { (base.start.a.stems, base.start.b.stems) = step.stems }
        settings = base
        courseBase = base
        undoStack = []
        courseDeckMoves = deckMoves; courseTakes = takes; courseFeels = []
        course = step
        courseSeen.insert(step.rawValue)
        UserDefaults.standard.set(Array(courseSeen), forKey: "lessonsSeen")
        guard let plan else { return }
        if step.lesson == .passing {
            if step.previous == nil { time = 0 } else if !step.isReading { previewTransition() } else { pause() }
            return
        }
        // Leave enough to hear, and for a cue be somewhere that differs from where it jumps to.
        if step == .play || time > (step == .cue ? 20 : plan.duration - 20) { time = 0 }
        if step != .play { play() }
    }

    /// Whether what this step asks for has been done.
    var courseAchieved: Bool {
        guard let step = course else { return false }
        switch step {
        case .play: return isPlaying
        case .drumsOff: return settings.start.a.stems[Stem.drums.rawValue] == 0
        case .drumsOn: return settings.start.b.stems[Stem.drums.rawValue] > 0
        case .cue: return !settings.jumps.isEmpty
        case .deck: return settings.moves.contains { $0.control == Control(side: .a, part: .running) && $0.value == 0 }
        case .effect: return abs(settings.start.a.effect) >= 0.35
        case .seek: return deckMoves > courseDeckMoves
        case .move: return settings.nudgeA != courseBase.nudgeA
        case .record: return takes > courseTakes
        case .listen: return isPlaying
        case .leave: return settings.exit != courseBase.exit
        case .enter: return settings.entry != courseBase.entry
        case .length: return settings.custom != nil
        case .feel: return courseFeels.count >= Self.feelsToTry
        case .match, .save, .keep: return false
        }
    }

    /// Through to the end: whoever has no songs yet starts on the screen just learnt.
    func finishCourse() {
        guard let lesson = course?.lesson else { return }
        endCourse()
        if !isReady, !isLoading { show(lesson) }
    }

    func endCourse() {
        guard let before = beforeCourse else { return }
        courseTask?.cancel()
        beforeCourse = nil
        course = nil
        stop()
        graph = nil
        screen = before.screen
        slotA = before.a; slotB = before.b
        isOpen = isReady
        settings = before.settings
        undoStack = before.undo
        time = before.time
    }

    // MARK: Saving

    static var library: URL { URL.documentsDirectory.appending(path: "내 리믹스") }

    func export() {
        guard let a = songA, let b = songB, exportProgress == nil, !refusesPractice() else { return }
        pause()
        exportProgress = 0
        let settings = settings, mix = mixToKeep()
        exporting = Task {
            defer { exportProgress = nil }
            do {
                try FileManager.default.createDirectory(at: Self.library, withIntermediateDirectories: true)
                let url = Self.freeURL(name: Self.name(a: a.title, b: b.title, mode: settings.mode))
                try await RemixExporter.export(a: a, b: b, settings: settings, to: url) { p in
                    Task { @MainActor in if self.exportProgress != nil { self.exportProgress = p } }
                }
                if let mix { await Self.keep(mix, for: url, in: store) }
                exportedIsTake = false
                exported = url
            } catch is CancellationError {
            } catch { alert = MixyError.render.localizedDescription }
        }
    }

    private typealias Keepsake = (a: Song, b: Song, isPassing: Bool, settings: RemixSettings, other: RemixSettings?)
    private func mixToKeep() -> Keepsake? {
        guard let a = songA, let b = songB else { return nil }
        return (a, b, screen == .passing, settings, course == nil ? parked : nil)
    }
    /// The mp3 is what counts: without room for the songs it is kept all the same, only to be played.
    private static func keep(_ mix: Keepsake, for mp3: URL, in store: MixStore) async {
        await Task.detached {
            guard let a = try? store.keep(mix.a), let b = try? store.keep(mix.b) else { return }
            try? store.save(SavedMix(name: mp3.lastPathComponent, isPassing: mix.isPassing, settings: mix.settings, other: mix.other, a: a, b: b), for: mp3)
        }.value
    }

    func cancelExport() { exporting?.cancel() }

    static func name(a: String, b: String, mode: RemixMode) -> String {
        let (first, second) = mode == .voiceB ? (b, a) : (a, b)
        return "\(first) \(mode == .join ? "→" : "×") \(second)".map { "/:\\".contains($0) ? "-" : String($0) }.joined().prefix(80).description
    }

    static func freeURL(name: String) -> URL {
        // Names that differ only in case are the same file in some places, such as a Mac.
        func plain(_ s: String) -> String { s.precomposedStringWithCanonicalMapping.lowercased() }
        let taken = Set(((try? FileManager.default.contentsOfDirectory(atPath: library.path)) ?? []).map(plain))
        var file = name + ".mp3", n = 2
        while taken.contains(plain(file)) { file = "\(name) \(n).mp3"; n += 1 }
        return library.appending(path: file)
    }
}
