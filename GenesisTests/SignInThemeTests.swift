import Foundation
import SwiftUI
import Testing
@testable import Genesis

/// VRS-24: the sign-in screen takes every colour from the theme, and its
/// system chrome follows the page (dark on a dark page, light on a light one).
@Suite("Sign-in screen colours")
struct SignInThemeTests {
    static let themes: [ReaderTheme] = ReaderTheme.allCases.filter { $0 != .automatic && $0 != .seasons }

    @Test func chromeFollowsThePage() {
        for theme in Self.themes {
            let paletteIsDark = theme.palette.isDark
            let themeIsDark = theme.isDark
            #expect(paletteIsDark == themeIsDark, "\(theme.rawValue)")
        }
    }

    @Test func colorSchemeMatchesThePage() {
        let night = ReaderTheme.night.palette.colorScheme
        let paper = ReaderTheme.paper.palette.colorScheme
        let starlight = ReaderTheme.starlight.palette.colorScheme
        #expect(night == .dark)
        #expect(starlight == .dark)
        #expect(paper == .light)
    }

    @Test func autoFollowsTheSystem() {
        let dark = ReaderTheme.automatic.resolved(for: .dark).palette.isDark
        let light = ReaderTheme.automatic.resolved(for: .light).palette.isDark
        #expect(dark)
        #expect(!light)
    }

    /// The Sign In button: the page colour on the accent, bold body text
    /// (large text under WCAG, so 3:1).
    @Test func submitButtonReads() {
        for theme in Self.themes {
            let palette = theme.palette
            let ratio = Self.contrast(palette.backgroundHex, palette.accentHex)
            #expect(ratio >= 3, "\(theme.rawValue): \(ratio)")
        }
    }

    /// The chosen side of Sign In / Create Account: the page colour on the
    /// text colour; the other side: the text colour on the surface.
    @Test func modeSwitchReads() {
        for theme in Self.themes {
            let palette = theme.palette
            let chosen = Self.contrast(palette.backgroundHex, palette.textHex)
            let other = Self.contrast(palette.textHex, palette.surfaceHex)
            #expect(chosen >= 4.5, "\(theme.rawValue) chosen: \(chosen)")
            #expect(other >= 4.5, "\(theme.rawValue) other: \(other)")
        }
    }

    /// Email and Password placeholders: the secondary colour on the row's surface.
    @Test func placeholdersRead() {
        for theme in Self.themes {
            let palette = theme.palette
            let ratio = Self.contrast(palette.secondaryTextHex, palette.surfaceHex)
            #expect(ratio >= 3, "\(theme.rawValue): \(ratio)")
        }
    }

    static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        let first = luminance(a)
        let second = luminance(b)
        return (max(first, second) + 0.05) / (min(first, second) + 0.05)
    }

    static func luminance(_ hex: UInt32) -> Double {
        func channel(_ shift: UInt32) -> Double {
            let value = Double((hex >> shift) & 0xFF) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
    }
}
