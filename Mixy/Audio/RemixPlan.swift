import Foundation

enum RemixMode: String, Codable, CaseIterable, Identifiable {
    case voiceA, voiceB, join
    case decks          // both songs from their first second to their last
    var id: String { rawValue }
}

struct RemixSettings: Equatable, Codable {
    var mode: RemixMode = .voiceA { didSet { if mode != oldValue { start = .standard(mode); moves = []; jumps = []; nudgeA = 0; nudgeB = 0; fineNudge = 0 } } }
    var start = MixState.standard(.voiceA)   // how the remix begins
    var moves: [Move] = []                   // recorded changes, in beat order
    var jumps: [Jump] = []                   // hot cues and restarts, in beat order
    var cuesA = [Double?](repeating: nil, count: 4), cuesB = [Double?](repeating: nil, count: 4)    // song seconds
    var isFree: Bool?                        // quantize is off; nil in mixes saved before there was a choice
    /// Whether what is done by hand lands on the beat.
    var quantize: Bool { get { isFree != true } set { isFree = newValue ? nil : true } }
    var effectA = Effect.filter, effectB = Effect.filter
    var speed = 1.0
    var pitchFollowsSpeed = false
    var nudgeA = 0.0, nudgeB = 0.0  // beats each song was moved by hand
    var fineNudge = 0.0             // seconds, on the song that is being fitted
    // Passing from song A to song B.
    var preset = Transition.Preset.auto
    var custom: Transition?         // changed by hand; replaces the preset
    var byStem = false              // every stem goes over at its own moment
    var stems = Transition.StemPass.standard
    var exit: Double?, entry: Double?   // where in each song the transition begins, in song seconds; nil is automatic
    // Corrections to what was detected; nil means automatic.
    var targetBPM: Double?
    var base: Side?                 // the song whose tempo the remix has
    var tempoFrom: Side { base ?? (mode == .voiceA || mode == .decks ? .b : .a) }
    var bpmA: Double?, bpmB: Double?
    var keyA: MusicalKey?, keyB: MusicalKey?
    var barShiftA = 0, barShiftB = 0    // beats the bar start was moved by hand
    var matchKeys = true
    var semitonesA = 0, semitonesB = 0

    func transition(from a: SongAnalysis, to b: SongAnalysis) -> Transition {
        var how = custom ?? preset.transition(from: a, to: b)
        how.stems = byStem ? stems : nil
        return how
    }

    subscript(cues side: Side) -> [Double?] {
        get { side == .a ? cuesA : cuesB }
        set { if side == .a { cuesA = newValue } else { cuesB = newValue } }
    }
}

/// Where each song sits on the remix timeline. Pure arithmetic, no audio.
struct RemixPlan: Equatable {
    struct Track: Equatable {
        var rate: Double            // song seconds per remix second
        var semitones: Double
        var anchorSource: Double    // this moment of the song…
        var anchorOutput: Double    // …is heard at this moment of the remix
        var downbeat = 0.0          // first bar line of the song, in song seconds
        var fadeIn: ClosedRange<Double>?
        var fadeOut: ClosedRange<Double>?
        var transition: Transition?
        var gain: Double
        var jumps: [Jump] = []
        struct Jump: Equatable { var time: Double, shift: Double }     // remix seconds, song seconds

        /// The jump in force at a moment of the remix.
        func jump(at time: Double) -> Jump? { jumps.last { $0.time <= time + 1e-6 } }

        /// Where in the song the deck is at `now`. A stopped deck stands still, unless it was moved since.
        func place(_ curve: DeckCurve, at now: Double) -> Double {
            source(at: curve.stopped(at: now).map { max($0, jump(at: now)?.time ?? 0) } ?? now)
        }

        /// Crossfade level at a moment of the remix.
        func fade(at time: Double) -> Double {
            // Starting or cueing a deck by hand brings it back, wherever the crossfade is.
            if let j = jump(at: time), j.time > (fadeOut?.lowerBound ?? -.infinity) { return 1 }
            guard let transition, let u = progress(at: time) else { return 1 }
            return transition.volume(leaving: fadeOut != nil, u)
        }
        /// How far through the transition a moment of the remix is.
        func progress(at time: Double) -> Double? {
            (fadeOut ?? fadeIn).map { min(1, max(0, (time - $0.lowerBound) / ($0.upperBound - $0.lowerBound))) }
        }
        /// Level of a stem during the transition, volume included.
        func level(_ stem: Stem, at time: Double) -> Double {
            guard let transition, let u = progress(at: time) else { return fade(at: time) }
            return fade(at: time) * transition.level(stem, leaving: fadeOut != nil, u)
        }
        func effect(at time: Double) -> (kind: Effect, amount: Double)? {
            guard let transition, let u = progress(at: time) else { return nil }
            if fadeOut != nil ? u <= 0 : u >= 1 { return nil }
            return transition.effect(leaving: fadeOut != nil, u)
        }
        /// What part of the song is heard at a moment of the remix.
        func source(at time: Double) -> Double { laidOut(at: time) + (jump(at: time)?.shift ?? 0) }
        /// The same, had there been no jumps.
        func laidOut(at time: Double) -> Double { anchorSource + (time - anchorOutput) * rate }
        func output(at source: Double) -> Double { anchorOutput + (source - anchorSource) / rate }
    }
    var a: Track, b: Track
    var bpm: Double
    var duration: Double

    init(a songA: SongAnalysis, b songB: SongAnalysis, settings s: RemixSettings) {
        var a = songA, b = songB
        a.bpm = s.bpmA ?? a.bpm; b.bpm = s.bpmB ?? b.bpm
        a.key = s.keyA ?? a.key; b.key = s.keyB ?? b.key
        func shifted(_ s: SongAnalysis, _ beats: Int) -> Double {
            let beat = 60 / s.bpm, x = (s.firstDownbeat + Double(beats) * beat).truncatingRemainder(dividingBy: 4 * beat)
            return x < 0 ? x + 4 * beat : x
        }
        if s.barShiftA != 0 { a.firstDownbeat = shifted(a, s.barShiftA) }
        if s.barShiftB != 0 { b.firstDownbeat = shifted(b, s.barShiftB) }
        // The guide keeps its timing; the guest is fitted onto it.
        let guestIsA = s.mode == .voiceA || s.mode == .decks
        let guide = guestIsA ? b : a, guest = guestIsA ? a : b

        let base = s.targetBPM ?? (s.tempoFrom == .a ? a.bpm : b.bpm)
        bpm = base * s.speed
        /// Half- and double-time readings of a tempo are interchangeable: use the one closest to the target.
        func fold(_ bpm: Double) -> Double { bpm * pow(2, log2(base / bpm).rounded()) }
        let guideBPM = fold(guide.bpm), guestBPM = fold(guest.bpm)
        let guideRate = bpm / guideBPM, guestRate = bpm / guestBPM
        let beat = 60 / bpm, bar = 4 * beat

        var guideShift = 0, guestShift = 0
        if s.matchKeys {
            (guestShift, guideShift) = Self.keyShifts(guest: guest.key, guide: guide.key, mashup: s.mode != .join)
        }
        let follow = s.pitchFollowsSpeed ? 12 * log2(s.speed) : 0

        /// Last bar line at or before `time`; a singer may come in slightly early, so allow half a beat.
        func barLine(_ song: SongAnalysis, _ songBPM: Double, before time: Double) -> Double {
            let length = 240 / songBPM
            let index = ((time + 30 / songBPM - song.firstDownbeat) / length).rounded(.down)
            return song.firstDownbeat + max(0, index) * length
        }
        let nudge = (guestIsA ? s.nudgeA : s.nudgeB) * beat + s.fineNudge
        let guideNudge = (guestIsA ? s.nudgeB : s.nudgeA) * beat
        var guideTrack = Track(rate: guideRate, semitones: Double(guideShift) + follow, anchorSource: guide.firstDownbeat,
                               anchorOutput: guideNudge, gain: Self.level(guide))
        var guestTrack = Track(rate: guestRate, semitones: Double(guestShift) + follow, anchorSource: 0,
                               anchorOutput: 0, gain: Self.level(guest))
        if s.mode == .join {
            func line(_ bar: Double) -> Double { s.quantize ? bar.rounded() : bar }
            let how = s.transition(from: a, to: b), bars = Double(how.bars), guideBar = 240 / guideBPM, guestBar = 240 / guestBPM
            guideTrack.anchorOutput += guide.firstDownbeat / guideRate
            // Leave where a late part of song A ends, unless told where.
            let leave = s.exit ?? (guide.sections.last { (0.45...0.92).contains($0 / guide.duration) } ?? guide.duration * 0.8) - bars * guideBar
            let lastBar = ((guide.duration - guide.firstDownbeat) / guideBar).rounded(.down) - bars
            let first = max(1, min(line((leave - guide.firstDownbeat) / guideBar), lastBar))
            let join = guideTrack.anchorOutput + first * bar
            // Song B's singer comes in as the transition ends.
            let arrive = s.entry ?? barLine(guest, guestBPM, before: guest.voiceStart) - bars * guestBar
            let into = max(0, min(line((arrive - guest.firstDownbeat) / guestBar), ((guest.duration - guest.firstDownbeat) / guestBar).rounded(.down) - bars - 1))
            guestTrack.anchorSource = guest.firstDownbeat + into * guestBar
            guestTrack.anchorOutput = join + nudge
            let fade = join...(join + bars * bar)
            guideTrack.fadeOut = fade
            guestTrack.fadeIn = fade
            guideTrack.transition = how
            guestTrack.transition = how
            duration = guestTrack.output(at: guest.duration)
        } else if s.mode == .decks {
            // Their first bar lines together, early enough for all of what comes before them.
            let lead = max(guide.firstDownbeat / guideRate, guest.firstDownbeat / guestRate)
            guideTrack.anchorOutput += lead
            guestTrack.anchorSource = guest.firstDownbeat
            guestTrack.anchorOutput = lead + nudge
            duration = 0        // below
        } else {
            // Two bars of the new backing, then the singer comes in.
            guestTrack.anchorSource = barLine(guest, guestBPM, before: guest.voiceStart)
            guestTrack.anchorOutput = 2 * bar + nudge
            duration = min(guideTrack.output(at: guide.duration), guestTrack.output(at: guest.duration) + bar)
        }
        guideTrack.downbeat = guide.firstDownbeat
        guestTrack.downbeat = guest.firstDownbeat
        self.a = guestIsA ? guestTrack : guideTrack
        self.b = guestIsA ? guideTrack : guestTrack
        self.a.semitones += Double(s.semitonesA)
        self.b.semitones += Double(s.semitonesB)

        guard !s.jumps.isEmpty || s.mode == .decks else { duration = max(duration, 1); return }
        /// Where a song runs out, after the last jump of a deck that is still playing.
        func end(_ track: inout Track, _ side: Side, _ length: Double) -> Double {
            track.jumps = s.jumps.filter { $0.side == side }.map { .init(time: $0.beat * beat, shift: $0.shift) }
            let stop = DeckCurve(s, side: side, bpm: bpm).stopped(at: .infinity), runs = stop == nil
            if let stop, s.mode == .decks { return stop }
            return track.output(at: length - (runs ? track.jumps.last?.shift ?? 0 : 0))
        }
        let endA = end(&self.a, .a, a.duration), endB = end(&self.b, .b, b.duration)
        switch s.mode {
        case .voiceA: duration = min(endB, endA + bar)
        case .voiceB: duration = min(endA, endB + bar)
        case .join: duration = endB
        case .decks: duration = max(endA, endB)
        }
        duration = max(duration, 1)
    }

    /// The plan without what happens during playback: a change here means starting the audio again.
    var layout: RemixPlan {
        var p = self
        p.a.jumps = []; p.b.jumps = []; p.duration = 0
        return p
    }

    private static func level(_ s: SongAnalysis) -> Double { min(3, max(0.3, 0.16 / s.loudness)) }

    /// Semitones to move each song so that both share a key. A voice sounds unnatural past about
    /// three semitones, so the rest of a big gap is taken up by the backing.
    static func keyShifts(guest: MusicalKey, guide: MusicalKey, mashup: Bool) -> (guest: Int, guide: Int) {
        var d = ((guide.majorTonic - guest.majorTonic) % 12 + 12) % 12
        if d > 6 { d -= 12 }
        // A short crossfade does not justify changing a whole song's pitch much.
        guard mashup else { return abs(d) <= 2 ? (d, 0) : (0, 0) }
        let voice = max(-3, min(3, d))
        return (voice, voice - d)
    }
}
