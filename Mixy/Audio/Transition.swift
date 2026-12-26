import Foundation

/// How one song hands over to the next. Everything is a function of the progress through it, 0...1.
struct Transition: Equatable, Codable {
    enum Volume: String, CaseIterable, Codable { case overlap, fade, inTurn, cut }
    enum Handover: String, CaseIterable, Codable { case swap, gradual, both }
    enum Colour: String, CaseIterable, Codable { case none, rise, sink, echo }

    var bars = 4
    var volume = Volume.fade, voice = Handover.swap, bass = Handover.swap, colour = Colour.none
    var stems: [StemPass]?      // in `Stem` order; each stem goes over at its own moment, in the way `volume` says
    static let lengths = [1, 2, 4, 8, 16]

    /// When one stem goes from song A to song B.
    struct StemPass: Equatable, Codable {
        var at: Double              // progress through the passage, 0...1
        var gradual = false
        /// The new beat first, then the bass, and the singer last.
        static let standard = [StemPass(at: 0.75), StemPass(at: 0.5, gradual: true), StemPass(at: 0.5), StemPass(at: 0.25)]
    }

    /// The stretch in which a stem changes over. At once means just before the beat, so that the beat itself is whole.
    /// Gradual is around the moment and shorter near the ends, so that the very start is all song B and the very end all song A.
    func stretch(of pass: StemPass) -> (from: Double, to: Double) {
        let quick = 0.25 / Double(bars * 4), half = min(0.25, pass.at, 1 - pass.at)
        if pass.gradual, volume != .cut, half > quick { return (pass.at - half, pass.at + half) }
        return pass.at < quick ? (0, quick / 4) : (pass.at - quick, pass.at)
    }

    enum Preset: String, CaseIterable, Codable {
        case auto, fade, rise, blend, echo, cut

        func transition(from a: SongAnalysis, to b: SongAnalysis) -> Transition {
            switch self {
            case .fade: return .init(bars: 4, volume: .fade, voice: .both, bass: .gradual)
            case .rise: return .init(bars: 8, volume: .fade, voice: .swap, bass: .swap, colour: .rise)
            case .blend: return .init(bars: 8, volume: .overlap, voice: .swap, bass: .swap)
            case .echo: return .init(bars: 2, volume: .inTurn, voice: .both, bass: .both, colour: .echo)
            case .cut: return .init(bars: 1, volume: .cut, voice: .both, bass: .both)
            case .auto:
                // The further apart the songs are, the less of them should be heard together.
                let ratio = log2(a.bpm / b.bpm), gap = abs(pow(2, ratio - ratio.rounded()) - 1)
                if gap > 0.1 { return Preset.echo.transition(from: a, to: b) }
                let shift = RemixPlan.keyShifts(guest: b.key, guide: a.key, mashup: false).guest
                let clash = shift == 0 && a.key.majorTonic != b.key.majorTonic
                return clash ? .init(bars: 4, volume: .fade, voice: .swap, bass: .swap) : Preset.blend.transition(from: a, to: b)
            }
        }
    }

    func volume(leaving: Bool, _ u: Double) -> Double {
        if stems != nil { return leaving ? (u >= 1 ? 0 : 1) : (u <= 0 ? 0 : 1) }
        return volume == .cut ? ((u >= 1) == leaving ? 0 : 1) : Self.crossfade(volume, leaving: leaving, u)
    }

    private static func crossfade(_ volume: Volume, leaving: Bool, _ u: Double) -> Double {
        func ramp(_ from: Double, _ to: Double) -> Double {     // equal power
            let x = min(1, max(0, (u - from) / (to - from)))
            return leaving ? cos(x * .pi / 2) : sin(x * .pi / 2)
        }
        switch volume {
        case .overlap: return leaving ? ramp(0.75, 1) : ramp(0, 0.25)
        case .fade, .cut: return ramp(0, 1)
        case .inTurn: return leaving ? ramp(0, 0.7) : ramp(0.3, 1)
        }
    }

    /// Extra level of a stem, on top of the volume.
    func level(_ stem: Stem, leaving: Bool, _ u: Double) -> Double {
        if let stems {
            let pass = stems[stem.rawValue], (from, to) = stretch(of: pass), x = min(1, max(0, (u - from) / (to - from)))
            if x >= 1 { return leaving ? 0 : 1 }
            return Self.crossfade(pass.gradual ? volume : .fade, leaving: leaving, x)
        }
        if volume == .cut { return 1 }      // nothing overlaps, so there is nothing to hand over
        let how: Handover
        switch stem { case .voice: how = voice; case .bass: how = bass; default: return 1 }
        let x: Double
        switch how {
        case .both: return 1
        case .gradual: x = min(1, max(0, u))
        case .swap: x = min(1, max(0, (u - 0.47) / 0.06))
        }
        return leaving ? 1 - x : x
    }

    /// The effect and how far it is turned. The leaving song keeps it, so that an echo can ring out.
    func effect(leaving: Bool, _ u: Double) -> (kind: Effect, amount: Double)? {
        let u = min(1, max(0, u))
        switch colour {
        case .none: return nil
        case .rise: return leaving ? (.filter, 0.8 * u) : (.filter, 0.7 * (1 - u))
        case .sink: return leaving ? (.filter, -0.85 * u) : nil
        case .echo: return leaving ? (.echo, min(1, u * 2.5)) : nil
        }
    }
}
