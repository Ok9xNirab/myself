import SwiftUI
import CoreText

/// The typeface note text is set in (Settings › Typography). The system designs work everywhere; the
/// named families are offered only where they're installed.
enum NoteFontFamily: String, CaseIterable, Identifiable {
    case system, serif, rounded, mono
    case avenir = "Avenir Next", charter = "Charter", georgia = "Georgia", helvetica = "Helvetica Neue"
    case iowan = "Iowan Old Style", palatino = "Palatino"

    var id: Self { self }

    var title: String {
        switch self {
        case .system: "System (SF Pro)"
        case .serif: "Serif (New York)"
        case .rounded: "Rounded (SF Pro Rounded)"
        case .mono: "Monospaced (SF Mono)"
        default: rawValue
        }
    }

    /// The families this device has.
    static var available: [NoteFontFamily] {
        allCases.filter { family in
            switch family {
            case .system, .serif, .rounded, .mono: return true
            default:
                #if os(macOS)
                return NSFontManager.shared.availableFontFamilies.contains(family.rawValue)
                #else
                return UIFont.familyNames.contains(family.rawValue)
                #endif
            }
        }
    }

    /// The family's font at `size` and `weight`, before italics and the Bengali cascade are added.
    func font(size: CGFloat, weight: PlatformFont.Weight) -> PlatformFont {
        let system = PlatformFont.systemFont(ofSize: size, weight: weight)
        #if os(macOS)
        typealias Design = NSFontDescriptor.SystemDesign
        #else
        typealias Design = UIFontDescriptor.SystemDesign
        #endif
        let design: Design? = switch self {
        case .system: nil
        case .serif: .serif
        case .rounded: .rounded
        case .mono: .monospaced
        default: nil
        }
        if self == .system { return system }
        if let design {
            guard let descriptor = system.fontDescriptor.withDesign(design) else { return system }
            #if os(macOS)
            return NSFont(descriptor: descriptor, size: size) ?? system
            #else
            return UIFont(descriptor: descriptor, size: size)
            #endif
        }
        #if os(macOS)
        let descriptor = NSFontDescriptor(fontAttributes: [.family: rawValue, .traits: [NSFontDescriptor.TraitKey.weight: weight.rawValue]])
        return NSFont(descriptor: descriptor, size: size) ?? system
        #else
        let descriptor = UIFontDescriptor(fontAttributes: [.family: rawValue, .traits: [UIFontDescriptor.TraitKey.weight: weight.rawValue]])
        return UIFont(descriptor: descriptor, size: size)
        #endif
    }
}

/// Fonts for note pages. Latin text uses the chosen family (`NoteFontFamily`, SF Pro by default) and Bengali the
/// system's Bengali face (SF Bangla), put first in the font's cascade list at its own weight.
enum NoteTypeface {
    static let defaultSize: CGFloat = 15.5
    static let defaultLineHeight: CGFloat = 1.7
    static let sizes: ClosedRange<CGFloat> = 12...24
    static let lineHeights: ClosedRange<CGFloat> = 1.2...2.4

    /// Body text size; headings and code are sized from it.
    static var bodySize: CGFloat {
        let value = UserDefaults.standard.double(forKey: PrefKey.noteFontSize)
        return value > 0 ? min(max(value, sizes.lowerBound), sizes.upperBound) : defaultSize
    }

    static var family: NoteFontFamily {
        UserDefaults.standard.string(forKey: PrefKey.noteFont).flatMap(NoteFontFamily.init) ?? .system
    }

    /// Line height as a multiple of the text size.
    static var lineHeightMultiple: CGFloat {
        let value = UserDefaults.standard.double(forKey: PrefKey.noteLineHeight)
        return value > 0 ? min(max(value, lineHeights.lowerBound), lineHeights.upperBound) : defaultLineHeight
    }

    /// Changes whenever a typography setting does, so views built from these fonts know to build again.
    static var signature: String { "\(family.rawValue)|\(bodySize)|\(lineHeightMultiple)" }

    static let bengaliFamily = "SF Bangla"

    private static var cache: [String: PlatformFont] = [:]

    static func platformFont(size: CGFloat, weight: PlatformFont.Weight = .regular,
                             italic: Bool = false, monospaced: Bool = false) -> PlatformFont {
        let family = monospaced ? NoteFontFamily.mono : family
        let key = "\(family.rawValue)|\(size)|\(weight.rawValue)|\(italic)|\(monospaced)"
        if let font = cache[key] { return font }

        var base = monospaced ? PlatformFont.monospacedSystemFont(ofSize: size, weight: weight) : family.font(size: size, weight: weight)
        var descriptor = base.fontDescriptor
        #if os(macOS)
        if italic { descriptor = descriptor.withSymbolicTraits(.italic) }
        descriptor = descriptor.addingAttributes([.cascadeList: [bengaliFont(size: size, weight: weight).fontDescriptor]])
        base = NSFont(descriptor: descriptor, size: size) ?? base
        #else
        if italic, let slanted = descriptor.withSymbolicTraits(.traitItalic) { descriptor = slanted }
        descriptor = descriptor.addingAttributes([.cascadeList: [bengaliFont(size: size, weight: weight).fontDescriptor]])
        base = UIFont(descriptor: descriptor, size: size)
        #endif
        cache[key] = base
        return base
    }

    static func font(size: CGFloat, weight: PlatformFont.Weight = .regular,
                     italic: Bool = false, monospaced: Bool = false) -> Font {
        Font(platformFont(size: size, weight: weight, italic: italic, monospaced: monospaced) as CTFont)
    }

    /// The system's Bengali font at `weight`, found the way text fallback would find it, so no hidden font name is
    /// spelled out. Regular text is set in Light (300), so `**bold**` (Medium, 500) stands out from it.
    private static func bengaliFont(size: CGFloat, weight: PlatformFont.Weight) -> PlatformFont {
        let bengaliWeight = weight.rawValue < 0.1 ? PlatformFont.Weight.light : weight
        let system = PlatformFont.systemFont(ofSize: size, weight: bengaliWeight)
        return CTFontCreateForString(system as CTFont, "অ" as CFString, CFRange(location: 0, length: 1)) as PlatformFont
    }

    /// `**bold**` text: medium (500), so it stands out without getting heavy. Text that's already at least that
    /// heavy, like a heading, keeps its weight.
    static func boldWeight(over weight: PlatformFont.Weight) -> PlatformFont.Weight {
        weight.rawValue >= PlatformFont.Weight.medium.rawValue ? weight : .medium
    }

    /// A line's height in notes: the same for Latin and Bengali text, and for a wrapped line as for the next
    /// paragraph's first, so text reads at one even rhythm (Bengali glyphs are taller, but get no extra room).
    static func lineHeight(_ size: CGFloat) -> CGFloat {
        (size * lineHeightMultiple).rounded()
    }

    /// The Latin font's own line height at `size`; SF Bangla's is taller, so it's never used for spacing.
    static func naturalHeight(_ size: CGFloat, weight: PlatformFont.Weight = .regular, monospaced: Bool = false) -> CGFloat {
        let font = monospaced ? PlatformFont.monospacedSystemFont(ofSize: size, weight: weight) : family.font(size: size, weight: weight)
        #if os(macOS)
        return ceil(font.ascender - font.descender + font.leading)
        #else
        return ceil(font.lineHeight)
        #endif
    }

    /// Extra space between lines that brings the system font's line up to `lineHeight`.
    static func lineSpacing(size: CGFloat, bengali: Bool) -> CGFloat {
        max(0, lineHeight(size) - naturalHeight(size))
    }

    /// Raises text set in a line `line` tall so it sits in the middle of the line instead of at the bottom.
    static func baselineOffset(size: CGFloat, line: CGFloat, monospaced: Bool = false) -> CGFloat {
        max(0, (line - naturalHeight(size, monospaced: monospaced)) / 2).rounded()
    }
}

/// Note text colours, the same in the editor and reader mode: softer than the label colour, as in Bear, with darker
/// headings, a soft green highlight.
enum NoteInk {
    static let text = dynamic(light: (0.24, 0.24, 0.26, 1), dark: (0.86, 0.86, 0.86, 1))
    static let heading = dynamic(light: (0.13, 0.13, 0.15, 1), dark: (0.95, 0.95, 0.95, 1))
    static let quote = dynamic(light: (0.42, 0.42, 0.45, 1), dark: (0.66, 0.66, 0.66, 1))
    static let highlight = dynamic(light: (0.78, 0.95, 0.45, 0.75), dark: (0.55, 0.75, 0.2, 0.35))
    /// Inline `code`: a muted pink.
    static let code = dynamic(light: (0.75, 0.22, 0.38, 1), dark: (0.98, 0.52, 0.65, 1))

    private static func dynamic(light: (CGFloat, CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat, CGFloat)) -> PlatformColor {
        #if os(macOS)
        NSColor(name: nil) { appearance in
            let c = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: c.3)
        }
        #else
        UIColor { traits in
            let c = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: c.0, green: c.1, blue: c.2, alpha: c.3)
        }
        #endif
    }
}
