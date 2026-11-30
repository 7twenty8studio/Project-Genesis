import SwiftUI
import UIKit

/// A paper theme for the reader and the rest of the app. Colours are muted
/// and warm; nothing is saturated.
enum ReaderTheme: String, Codable, CaseIterable, Identifiable, Sendable {
    /// Follows the system: Paper by day, Slate by night.
    case automatic
    case paper
    case cream
    case sepia
    case parchment
    case slate
    case highContrast
    /// A soft, warm dark page for reading in bed (free).
    case night
    case midnight
    /// A deep night-blue page with a faint field of stars (Premium).
    case starlight
    case sage
    /// Follows the calendar: Autumn, Winter, Spring or Summer (southern
    /// hemisphere seasons where the person lives there).
    case seasons
    case autumn
    case winter
    case spring
    case summer
    // Scene themes (Premium), in the picker's order: an illustrated scene
    // behind the words (`ThemeScene`).
    /// A misty cedar grove.
    case forest
    /// A stormy lake with swells at the foot.
    case ocean
    /// A fireside with embers rising from the coals.
    case hearth
    /// The page of an open leather-bound Bible, with gilt edges (Founders
    /// only, VRS-26: the Founder's pass unlocks it, Premium doesn't).
    case leather

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: String(localized: "Auto", comment: "Reader theme name")
        case .paper: String(localized: "Paper", comment: "Reader theme name")
        case .cream: String(localized: "Cream", comment: "Reader theme name")
        case .sepia: String(localized: "Sepia", comment: "Reader theme name")
        case .parchment: String(localized: "Parchment", comment: "Reader theme name")
        case .slate: String(localized: "Slate", comment: "Reader theme name")
        case .highContrast: String(localized: "Contrast", comment: "Reader theme name")
        case .night: String(localized: "Night", comment: "Reader theme name")
        case .midnight: String(localized: "Midnight", comment: "Reader theme name")
        case .starlight: String(localized: "Starlight", comment: "Reader theme name: a night-blue page with faint stars")
        case .sage: String(localized: "Sage", comment: "Reader theme name")
        case .seasons: String(localized: "Seasons", comment: "Reader theme name: follows the time of year")
        case .autumn: String(localized: "Autumn", comment: "Reader theme name")
        case .winter: String(localized: "Winter", comment: "Reader theme name")
        case .spring: String(localized: "Spring", comment: "Reader theme name")
        case .summer: String(localized: "Summer", comment: "Reader theme name")
        case .forest: String(localized: "Forest", comment: "Reader theme name: a misty cedar grove")
        case .ocean: String(localized: "Ocean", comment: "Reader theme name: a stormy lake")
        case .hearth: String(localized: "Hearth", comment: "Reader theme name: a fireside page")
        case .leather: String(localized: "Leather Bound", comment: "Reader theme name: the page of a leather-bound Bible (Founders only)")
        }
    }

    /// The illustrated scene behind the words, for the scene themes.
    var scene: ThemeScene? {
        switch self {
        case .forest: .forest
        case .ocean: .ocean
        case .hearth: .hearth
        case .leather: .leather
        default: nil
        }
    }

    /// Resolves `.automatic` for the current appearance.
    func resolved(for scheme: ColorScheme, on date: Date = .now) -> ReaderTheme {
        switch self {
        case .automatic: scheme == .dark ? .slate : .paper
        case .seasons: Season.current(on: date).theme
        default: self
        }
    }

    /// The season a seasonal theme belongs to (its colours and drifting leaves,
    /// snow, blossom or summer light).
    var season: Season? {
        switch self {
        case .autumn: .autumn
        case .winter: .winter
        case .spring: .spring
        case .summer: .summer
        case .seasons: Season.current()
        default: nil
        }
    }

    /// Only for Founders (the Founder's pass), never part of Premium.
    var isFoundersOnly: Bool { self == .leather }

    /// Premium themes are printed on textured paper: a faint grain and fibres.
    /// Night keeps the book feel on its dark page too.
    var hasPaperTexture: Bool { isPremium || self == .night }

    /// Starlight's paper carries a sparse, faint field of stars.
    var hasStars: Bool { self == .starlight }

    var isDark: Bool {
        switch self {
        case .slate, .highContrast, .night, .midnight, .starlight, .forest, .ocean, .hearth: true
        default: false
        }
    }

    /// Themes that come with Versely Premium (including the seasons). Auto,
    /// Paper, Sepia, Slate, High Contrast and Night stay free, so a readable
    /// light, dark, night and high-contrast choice is always available.
    var isPremium: Bool {
        switch self {
        case .cream, .parchment, .midnight, .starlight, .sage, .seasons, .autumn, .winter, .spring, .summer,
             .forest, .ocean, .hearth: true
        // Founders only (`isFoundersOnly`), not Premium.
        case .automatic, .paper, .sepia, .slate, .highContrast, .night, .leather: false
        }
    }

    var palette: ThemePalette {
        switch self {
        case .automatic, .paper:
            ThemePalette(background: 0xFBF8F1, surface: 0xF3EEE3, text: 0x2B2A27, secondaryText: 0x7D776B, accent: 0xA8844E, separator: 0xE4DDCD)
        case .cream:
            ThemePalette(background: 0xF6EFDF, surface: 0xEDE4CF, text: 0x2F2B24, secondaryText: 0x7E7564, accent: 0xA07C44, separator: 0xE0D5BD)
        case .sepia:
            ThemePalette(background: 0xEFE3CC, surface: 0xE5D6BA, text: 0x44372A, secondaryText: 0x806D57, accent: 0x94703C, separator: 0xD9C8A8)
        case .parchment:
            ThemePalette(background: 0xE9DCC0, surface: 0xDFD0B0, text: 0x3B3225, secondaryText: 0x76694F, accent: 0x6F7042, separator: 0xD2C19D)
        case .slate:
            ThemePalette(background: 0x1E2226, surface: 0x272C31, text: 0xDAD5C8, secondaryText: 0x8D9196, accent: 0xC9A96E, separator: 0x353B41)
        case .highContrast:
            ThemePalette(background: 0x000000, surface: 0x141414, text: 0xFFFFFF, secondaryText: 0xC8C8C8, accent: 0xF0CF86, separator: 0x3A3A3A)
        // Night: warm, dim and easy on tired eyes (text about 10:1, under
        // the glare of pure white on black, still well above WCAG AA).
        case .night:
            ThemePalette(background: 0x1F1A16, surface: 0x29231E, text: 0xD4C2A2, secondaryText: 0x9C8C78, accent: 0xB89466, separator: 0x3A322B)
        case .midnight:
            ThemePalette(background: 0x161B26, surface: 0x1E2432, text: 0xD6D9E0, secondaryText: 0x8A91A0, accent: 0xB9A77C, separator: 0x2C3342)
        case .starlight:
            ThemePalette(background: 0x111A2C, surface: 0x18233A, text: 0xC9CFDB, secondaryText: 0x8E98AB, accent: 0xB8A97F, separator: 0x26324A)
        case .sage:
            ThemePalette(background: 0xEEF0E6, surface: 0xE3E7D8, text: 0x2C3128, secondaryText: 0x6F7866, accent: 0x6E7F5A, separator: 0xD3D9C4)
        case .seasons:
            Season.current().theme.palette
        // Seasonal papers: muted, like a book's endpapers through the year.
        case .autumn:
            ThemePalette(background: 0xF3E8D6, surface: 0xEADBC3, text: 0x36291F, secondaryText: 0x80695A, accent: 0xA65F34, separator: 0xDDCAAE)
        case .winter:
            ThemePalette(background: 0xEEF1F2, surface: 0xE2E7EA, text: 0x262C33, secondaryText: 0x6E7782, accent: 0x5D7A8E, separator: 0xD3DADF)
        case .spring:
            ThemePalette(background: 0xF6EFEC, surface: 0xEDE2DE, text: 0x2F2A2B, secondaryText: 0x7C7072, accent: 0xA86F7E, separator: 0xE3D5D1)
        case .summer:
            ThemePalette(background: 0xF5EFE1, surface: 0xEBE2CF, text: 0x2C2B25, secondaryText: 0x76725F, accent: 0x4E8481, separator: 0xDDD3BC)
        // Scene themes: the page colour is the scene's, under its shading.
        // Text is at least 10:1 and secondary text and accents at least
        // 4.5:1 on it (SceneThemeTests); the scene's shading keeps the
        // words on that colour.
        case .forest:
            ThemePalette(background: 0x192D27, surface: 0x213A33, text: 0xF1EBDA, secondaryText: 0xB9C2B0, accent: 0xA9BE9A, separator: 0x2C463E)
        case .ocean:
            ThemePalette(background: 0x1B2632, surface: 0x223040, text: 0xEAF0F5, secondaryText: 0xA3B2C0, accent: 0x9DB5C7, separator: 0x2E3D4D)
        case .hearth:
            ThemePalette(background: 0x211A17, surface: 0x2B231F, text: 0xF2E6D4, secondaryText: 0xB7A28C, accent: 0xD49A6A, separator: 0x3A302A)
        // Leather Bound: the book's cream page, walnut ink, a gilt-brown accent.
        case .leather:
            ThemePalette(background: 0xF4E6CC, surface: 0xEADAB9, text: 0x2B2018, secondaryText: 0x6E5640, accent: 0x8A5A2B, separator: 0xDCC8A4)
        }
    }
}

/// A season of the year, for the seasonal themes.
enum Season: String, CaseIterable, Sendable {
    case autumn, winter, spring, summer

    var theme: ReaderTheme {
        switch self {
        case .autumn: .autumn
        case .winter: .winter
        case .spring: .spring
        case .summer: .summer
        }
    }

    /// Meteorological seasons (autumn is September to November in the
    /// north), flipped for the southern hemisphere.
    static func current(on date: Date = .now, region: String? = Locale.current.region?.identifier) -> Season {
        let month = Calendar(identifier: .gregorian).component(.month, from: date)
        let northern: Season = switch month {
        case 3...5: .spring
        case 6...8: .summer
        case 9...11: .autumn
        default: .winter
        }
        guard let region, southernRegions.contains(region) else { return northern }
        return switch northern {
        case .spring: .autumn
        case .summer: .winter
        case .autumn: .spring
        case .winter: .summer
        }
    }

    private static let southernRegions: Set<String> = [
        "AR", "AU", "BO", "BR", "BW", "CL", "FJ", "LS", "MG", "MU", "MZ", "NA", "NZ",
        "PE", "PG", "PY", "SZ", "UY", "ZA", "ZM", "ZW",
    ]
}

/// Resolved colours for one theme, usable from both SwiftUI and UIKit.
struct ThemePalette: Equatable, Sendable {
    let backgroundHex: UInt32
    let surfaceHex: UInt32
    let textHex: UInt32
    let secondaryTextHex: UInt32
    let accentHex: UInt32
    let separatorHex: UInt32

    init(background: UInt32, surface: UInt32, text: UInt32, secondaryText: UInt32, accent: UInt32, separator: UInt32) {
        backgroundHex = background
        surfaceHex = surface
        textHex = text
        secondaryTextHex = secondaryText
        accentHex = accent
        separatorHex = separator
    }

    var uiBackground: UIColor { UIColor(hex: backgroundHex) }
    var uiSurface: UIColor { UIColor(hex: surfaceHex) }
    var uiText: UIColor { UIColor(hex: textHex) }
    var uiSecondaryText: UIColor { UIColor(hex: secondaryTextHex) }
    var uiAccent: UIColor { UIColor(hex: accentHex) }
    var uiSeparator: UIColor { UIColor(hex: separatorHex) }

    var background: Color { Color(uiColor: uiBackground) }
    var surface: Color { Color(uiColor: uiSurface) }
    var text: Color { Color(uiColor: uiText) }
    var secondaryText: Color { Color(uiColor: uiSecondaryText) }
    var accent: Color { Color(uiColor: uiAccent) }
    var separator: Color { Color(uiColor: uiSeparator) }

    /// A dark page (its background darker than mid-grey), so system controls
    /// drawn over it (navigation titles, text field prompts, segmented
    /// controls) use their dark appearance. Matches `ReaderTheme.isDark`.
    var isDark: Bool {
        func channel(_ shift: UInt32) -> Double {
            let value = Double((backgroundHex >> shift) & 0xFF) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
        return luminance < 0.18
    }

    /// The colour scheme that matches the page.
    var colorScheme: ColorScheme { isDark ? .dark : .light }
}

/// Highlight colours. Each has a name so meaning never depends on colour alone.
enum HighlightColor: String, Codable, CaseIterable, Identifiable, Sendable {
    case yellow, blue, green, purple, pink, orange

    var id: String { rawValue }

    var title: String {
        switch self {
        case .yellow: String(localized: "Yellow", comment: "Highlight color")
        case .blue: String(localized: "Blue", comment: "Highlight color")
        case .green: String(localized: "Green", comment: "Highlight color")
        case .purple: String(localized: "Purple", comment: "Highlight color")
        case .pink: String(localized: "Pink", comment: "Highlight color")
        case .orange: String(localized: "Orange", comment: "Highlight color")
        }
    }

    private var hex: UInt32 {
        switch self {
        case .yellow: 0xF2D98B
        case .blue: 0xA9C7E8
        case .green: 0xB9D8A8
        case .purple: 0xCBB7E3
        case .pink: 0xEDB8C8
        case .orange: 0xF2C39B
        }
    }

    /// The swatch colour shown in pickers.
    var swatch: Color { Color(uiColor: UIColor(hex: hex)) }

    /// A shape for each colour, shown on swatches when Differentiate Without
    /// Colour is on (Settings › Accessibility › Display & Text Size).
    var symbol: String {
        switch self {
        case .yellow: "circle.fill"
        case .blue: "square.fill"
        case .green: "triangle.fill"
        case .purple: "diamond.fill"
        case .pink: "heart.fill"
        case .orange: "star.fill"
        }
    }

    /// A distinct underline for each colour in the reader, with Differentiate
    /// Without Colour on, so highlights can be told apart without colour.
    var underline: NSUnderlineStyle {
        switch self {
        case .yellow: [.single]
        case .blue: [.double]
        case .green: [.single, .patternDash]
        case .purple: [.single, .patternDot]
        case .pink: [.single, .patternDashDot]
        case .orange: [.thick]
        }
    }

    /// The wash drawn behind highlighted text. Softer on dark themes.
    func textBackground(onDarkTheme isDark: Bool) -> UIColor {
        UIColor(hex: hex).withAlphaComponent(isDark ? 0.32 : 0.6)
    }
}

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }
}
