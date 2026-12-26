import SwiftUI

/// Colour sets shared by the four hot cues, the four stems, the two circles of the first screen and the app icon,
/// chosen in `LookView` and `ToneView`.
enum CueTone: String, CaseIterable, Identifiable {
    case y2k, jelly, aurora, candy, cherry      // after palettes on color.adobe.com/explore
    case vivid, warm, cool, warmPastel, coolPastel, mono
    static let standard = y2k
    var id: String { rawValue }

    var name: String {
        switch self {
        case .y2k: "Y2K"; case .jelly: "젤리"; case .aurora: "오로라"; case .candy: "캔디"; case .cherry: "체리"
        case .vivid: "원색"; case .warm: "웜톤"; case .cool: "쿨톤"
        case .warmPastel: "웜 파스텔"; case .coolPastel: "쿨 파스텔"; case .mono: "무채색"
        }
    }

    private var codes: [Int] {
        switch self {
        case .y2k: [0xFF5B22, 0xF2BB05, 0xDBB8FF, 0xAEE6ED]
        case .jelly: [0xFFEB5D, 0x40CC9F, 0x00AEBF, 0x7C62D6]
        case .aurora: [0xD98BAF, 0x7472A6, 0x0396A6, 0x04BFAD]
        case .candy: [0xF16A90, 0xEF78F0, 0x8774F4, 0x5853EF]
        case .cherry: [0xF2C534, 0xD56289, 0xEBC8E6, 0x9AA253]
        case .vivid: [0xE53935, 0xFDD835, 0x43A047, 0x1E66E5]
        case .warm: [0xC2303A, 0xEE7A30, 0xF2B632, 0x8F4630]
        case .cool: [0x1B4F9C, 0x3BAFE0, 0x1C9C8C, 0x7A5BD0]
        case .warmPastel: [0xF7ADAD, 0xFBCB9C, 0xF8E79A, 0xEFBBDD]
        case .coolPastel: [0xADCDF5, 0xAEE5E0, 0xCBBFF5, 0xC8EBC2]
        case .mono: [0x2B2B2B, 0x6B6B6B, 0xA3A3A3, 0xD6D6D6]
        }
    }

    /// The colours of the two circles, as drawn in the pictures `Blend-…` and `AppIcon-…`.
    private var ends: (a: Int, b: Int) {
        switch self {
        case .y2k: (0x3939FF, 0xFF6A2E)
        case .jelly: (0x0079BF, 0xFFEB5D)
        case .aurora: (0x553FA6, 0x04BFAD)
        case .candy: (0x4E52DA, 0xF16A90)
        case .cherry: (0xAE3357, 0xF2C534)
        case .vivid: (0xE53935, 0x1E66E5)
        case .warm: (0xB3202C, 0xF2B632)
        case .cool: (0x1B4F9C, 0x17A08F)
        case .warmPastel: (0xEB8C8C, 0xF8DF8A)
        case .coolPastel: (0x8FB4F0, 0x9BE0D3)
        case .mono: (0x1C1C1C, 0xC8C8C8)
        }
    }
    private func code(_ side: Side, dark: Bool) -> Int {
        if self == .mono, dark { return side == .a ? 0x5C5C5C : 0xF0F0F0 }       // as in the dark version of its picture
        return side == .a ? ends.a : ends.b
    }
    func color(_ side: Side) -> Color { Color(light: code(side, dark: false), dark: code(side, dark: true)) }
    func ink(_ side: Side) -> Color { Self.ink(light: code(side, dark: false), dark: code(side, dark: true)) }
    /// From the colour of circle A to that of B, kept apart from the background, for waveforms.
    var ramp: [Color] { Self.ramps[self]! }
    private static let ramps = Dictionary(uniqueKeysWithValues: allCases.map { tone in
        (tone, (0..<WaveLook.steps).map { i in
            func code(_ dark: Bool) -> Int {
                let u = Double(i) / Double(WaveLook.steps - 1), a = tone.code(.a, dark: dark), b = tone.code(.b, dark: dark)
                return clear(blend(a, b, u), dark: dark)
            }
            return Color(light: code(false), dark: code(true))
        })
    })
    private static func blend(_ a: Int, _ b: Int, _ u: Double) -> Int { [16, 8, 0].reduce(0) { $0 << 8 | Int(((part(a, $1) * (1 - u) + part(b, $1) * u) * 255).rounded()) } }
    /// Darker on white or lighter on black, just as far as needed.
    private static func clear(_ code: Int, dark: Bool) -> Int {
        for u in stride(from: 0.0, to: 0.7, by: 0.05) {
            let c = blend(code, dark ? 0xFFFFFF : 0x000000, u), l = luminance(c) + 0.05
            if dark ? l / 0.0616 >= 2.4 : 1.05 / l >= 1.8 { return c }
        }
        return code
    }
    var blend: String { "Blend-" + rawValue }
    /// Name for `setAlternateIconName`; the standard set is the app's own icon.
    var icon: String? { self == .standard ? nil : "AppIcon-" + rawValue }

    /// In `Stem` order. The voice is the purest colour and the drums the palest, so that they stay apart when laid over each other.
    private var stems: [Int] {
        switch self {
        case .y2k: [0x3939FF, 0xFF5B22, 0xC49AF5, 0x86D3DE]
        case .jelly: [0x0079BF, 0x40CC9F, 0x7C62D6, 0xF6DC47]
        case .aurora: [0x553FA6, 0x0396A6, 0xD98BAF, 0x8ADDD3]
        case .candy: [0x4E52DA, 0xF16A90, 0xA092F6, 0xF2A8F3]
        case .cherry: [0xAE3357, 0x9AA253, 0xF2C534, 0xE3B5DC]
        case .vivid: [0xE53935, 0x2FA04A, 0x1E66E5, 0xF5C518]
        case .warm: [0xB3202C, 0xEE7A30, 0x87503E, 0xE3B672]
        case .cool: [0x1B4F9C, 0x17A08F, 0x7565C2, 0x8FBEDF]
        case .warmPastel: [0xDB4C4C, 0xEE9F4A, 0xBD8A96, 0xF0CBA6]
        case .coolPastel: [0x3350D4, 0x2FA39B, 0x928CD0, 0xA9CBEE]
        case .mono: [0x1C1C1C, 0x5E5E5E, 0x8E8E8E, 0xC2C2C2]
        }
    }
    /// Dark colours would sink into a dark background.
    private func code(_ stem: Stem, dark: Bool) -> Int {
        let code = stems[stem.rawValue]
        guard dark else { return code }
        if self == .mono { return Self.greys[stem.rawValue] }
        return Self.lifted(code)
    }
    private func code(_ i: Int, dark: Bool) -> Int { dark ? self == .mono ? Self.greys[i] : Self.lifted(codes[i]) : codes[i] }
    private static let greys = [0xF2F2F2, 0xB8B8B8, 0x8A8A8A, 0x606060]
    private static func lifted(_ code: Int) -> Int {
        let mix = max(0, 0.16 - Self.luminance(code)) * 2.4
        return [16, 8, 0].reduce(0) { $0 << 8 | Int(((Self.part(code, $1) * (1 - mix) + mix) * 255).rounded()) }
    }
    func color(_ stem: Stem) -> Color {
        Color(light: code(stem, dark: false), dark: code(stem, dark: true))
    }
    func ink(_ stem: Stem) -> Color {
        Self.ink(light: code(stem, dark: false), dark: code(stem, dark: true))
    }

    func color(_ i: Int) -> Color { Color(light: code(i, dark: false), dark: code(i, dark: true)) }

    /// Black or white, whichever reads better on the colour.
    func ink(_ i: Int) -> Color {
        Self.ink(light: code(i, dark: false), dark: code(i, dark: true))
    }
    private static func ink(light: Int, dark: Int) -> Color {
        func best(_ code: Int) -> Int { luminance(code) > 0.179 ? 0x000000 : 0xFFFFFF }
        return Color(light: best(light), dark: best(dark))
    }

    private static func luminance(_ code: Int) -> Double {
        let linear = [16, 8, 0].map { pow(part(code, $0), 2.2) }
        return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
    }

    private static func part(_ code: Int, _ shift: Int) -> Double { Double((code >> shift) & 0xFF) / 255 }
}

/// Every tone with its stem and hot cue colours; tap to use it.
struct CueTonePicker: View {
    @AppStorage("cueTone") private var tone = CueTone.standard

    var body: some View {
        LazyVGrid(columns: [GridItem(spacing: 10), GridItem()], spacing: 10) {
            ForEach(CueTone.allCases) { t in
                Button { tone = t } label: {
                    VStack(spacing: 6) {
                        HStack(spacing: 4) {
                            ForEach(Stem.allCases) { s in
                                Image(systemName: s.icon).font(.caption2.bold()).foregroundStyle(t.ink(s))
                                    .frame(maxWidth: .infinity, minHeight: 26).background(t.color(s), in: .rect(cornerRadius: 6))
                            }
                        }
                        HStack(spacing: 4) {
                            ForEach(0..<4, id: \.self) { i in
                                Text("\(i + 1)").font(.caption.bold()).foregroundStyle(t.ink(i))
                                    .frame(maxWidth: .infinity, minHeight: 26).background(t.color(i), in: .rect(cornerRadius: 6))
                            }
                        }
                        Text(t.name).font(.footnote.weight(t == tone ? .semibold : .regular)).foregroundStyle(Color.primary)
                    }
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 12).strokeBorder(t == tone ? Color.accentColor : Color(.separator), lineWidth: t == tone ? 2 : 1))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(t.name).accessibilityAddTraits(t == tone ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
        .sensoryFeedback(.selection, trigger: tone)
    }
}
