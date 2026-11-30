import CoreGraphics
import Foundation

/// Leather Bound (VRS-26, Founders only): the reader as the page of an open
/// leather-bound Bible. The words sit on the book's cream page; the tooled
/// leather shows above it, the gilt fore-edge down the right side, and on an
/// area wider than tall (iPad sideways, the open Duo, the two-page spread)
/// the open book with its gutter in the middle. iPad and Duo shapes have
/// their own pictures (`Art`), so the whole book shows there.
///
/// The pictures are built by Tools/Themes/make_leather.py; the page's bounds
/// below are the ones it prints. With Gentle Motion a glint of light runs
/// slowly down the gilt edges now and then, a candle-warm light breathes over
/// the page, and a few motes drift in it, all under the words. Everything
/// here is pure, so tests and the still agree.
enum LeatherBound {
    static let tallName = "ThemeSceneLeather"

    /// The pictures: one per shape of reading area. A phone held upright
    /// gets the tall page, and sideways (or the spread) the wide open book,
    /// both stretched or cropped to fill it. Areas closer to square (an iPad
    /// either way, the iPhone Duo folded or open) get pictures painted in
    /// their own shape (3:4 and 4:3), so the whole book shows there, gilt
    /// edges and all, with almost nothing cropped.
    enum Art: Sendable, CaseIterable {
        case tall, wide, padTall, padWide
        /// One page centred on the leather, for a wide area showing one
        /// page of text (scrolling, or the spread turned off): the open
        /// book would put its gutter through the middle of the words.
        case single

        var name: String {
            switch self {
            case .tall: "ThemeSceneLeather"
            case .wide: "ThemeSceneLeatherWide"
            case .padTall: "ThemeSceneLeatherPad"
            case .padWide: "ThemeSceneLeatherPadWide"
            case .single: "ThemeSceneLeatherSingle"
            }
        }

        var giltName: String { name + "Gilt" }

        /// Width over height: 1536 × 2752 px, 2752 × 1536, 2055 × 2752 and
        /// 2752 × 2055.
        var aspect: CGFloat {
            switch self {
            case .tall: 1536.0 / 2752.0
            case .wide: 2752.0 / 1536.0
            case .padTall: 2055.0 / 2752.0
            case .padWide: 2752.0 / 2055.0
            case .single: LeatherBound.singleAspect
            }
        }

        var isWide: Bool { self == .wide || self == .padWide }

        /// The cream page, as shares of the picture (make_leather.py). The
        /// open books' pages are both pages together.
        var page: Page {
            switch self {
            case .tall: Page(top: 0.0916, bottom: 0.8452, left: 0.0, right: 0.8757)
            case .wide: Page(top: 0.0143, bottom: 0.9134, left: 0.0342, right: 0.9509)
            case .padTall: Page(top: 0.0908, bottom: 0.8463, left: 0.0, right: 0.8457)
            case .padWide: Page(top: 0.1217, bottom: 0.8423, left: 0.0640, right: 0.9219)
            case .single: LeatherBound.singlePage
            }
        }
    }

    /// The picture for a reading area: the iPad's when the area's shape is
    /// nearer its 3:4 or 4:3 than the phone's (`padTallFrom`, `padWideUpTo`).
    /// A wide area shows the open book only while it shows two pages
    /// (`openBook`); otherwise one page on the leather (`single`).
    static func art(for size: CGSize, openBook: Bool = true) -> Art {
        guard size.height > 0, size.width > 0 else { return .tall }
        let ratio = size.width / size.height
        if ratio >= 1, !openBook { return .single }
        if ratio >= 1 { return ratio < padWideUpTo ? .padWide : .wide }
        return ratio > padTallFrom ? .padTall : .tall
    }

    /// Between the phone's and the iPad's shapes (0.56 and 0.75 upright,
    /// 1.79 and 1.34 sideways).
    static let padTallFrom: CGFloat = 0.65
    static let padWideUpTo: CGFloat = 1.55

    /// The cream page, as shares of each picture (make_leather.py).
    struct Page: Sendable {
        let top, bottom, left, right: CGFloat
    }

    /// In the tall pictures the page starts at the left edge, under the
    /// facing page's shadow, which has faded by `tallPageStart`.
    static let tallPageStart: CGFloat = 0.05

    /// How much of the gilt fore-edge shows down the right of a phone held
    /// upright (wide enough for the glint to read on a phone).
    static let foreEdge: CGFloat = 30
    /// Room between the fore-edge (or the iPad book's printed frame and
    /// gutter) and the words.
    static let foreEdgeGap: CGFloat = 12

    static func usesWide(_ size: CGSize) -> Bool {
        art(for: size).isWide
    }

    /// Where the phone pictures' page goes, top to bottom: the top just
    /// under the status bar's band, so the running head is on the page; the
    /// bottom low enough that the page number is on it too, with a strip of
    /// leather under the home indicator.
    static func pageSpan(in size: CGSize, safeTop: CGFloat, safeBottom: CGFloat) -> ClosedRange<CGFloat> {
        let top = max(0, safeTop) + 4
        let bottom = size.height - max(0, safeBottom) * 0.4
        return top...max(top + 1, bottom)
    }

    /// The picture's frame on a reading area.
    ///
    /// - Tall (phone): the page fills from the top band to the foot; the
    ///   picture is held to the right so a strip of the gilt fore-edge
    ///   (`foreEdge`) shows there, stretched sideways if it must be, so the
    ///   page still reaches the left edge.
    /// - Wide (phone sideways): the open book, centred so the gutter is in
    ///   the middle, wide enough to cover the area.
    /// - The iPad pictures just cover the area: the page held to the right
    ///   (anything cropped is on the spine side, never the fore-edge), the
    ///   open book centred.
    static func artFrame(in size: CGSize, safeTop: CGFloat, safeBottom: CGFloat, openBook: Bool = true) -> CGRect {
        let art = Self.art(for: size, openBook: openBook)
        switch art {
        case .padTall, .padWide, .single:
            let height = max(size.height, size.width / art.aspect)
            let width = height * art.aspect
            let x = art == .padTall ? size.width - width : (size.width - width) / 2
            return CGRect(x: x, y: (size.height - height) / 2, width: width, height: height)
        case .wide:
            let span = pageSpan(in: size, safeTop: safeTop, safeBottom: safeBottom)
            let page = art.page
            let height = (span.upperBound - span.lowerBound) / (page.bottom - page.top)
            let width = max(height * art.aspect, size.width)
            return CGRect(x: (size.width - width) / 2, y: span.lowerBound - page.top * height, width: width, height: height)
        case .tall:
            let span = pageSpan(in: size, safeTop: safeTop, safeBottom: safeBottom)
            let page = art.page
            let height = (span.upperBound - span.lowerBound) / (page.bottom - page.top)
            let pageRight = size.width - foreEdge
            let width = max(height * art.aspect, pageRight / (page.right - tallPageStart))
            return CGRect(x: pageRight - page.right * width, y: span.lowerBound - page.top * height, width: width, height: height)
        }
    }

    /// Room kept on the right of a phone's tall area, so the words stay on
    /// the page and off the fore-edge. Elsewhere see `textRoom`.
    static func rightRoom(in size: CGSize) -> CGFloat {
        art(for: size) == .tall ? foreEdge + foreEdgeGap : 0
    }

    /// The single page's picture (make_leather.py): 4:3, the page running
    /// from top to bottom, centred.
    static let singleAspect: CGFloat = 2752.0 / 2064.0
    static let singlePage = Page(top: 0, bottom: 1, left: 0.235, right: 0.766)

    /// The iPad open book's printed frame (its rules, the same on both
    /// sides) and how far its gutter's shadow reaches either side of the
    /// middle (the wider side, 0.5 − 0.4673, kept on both so the two pages
    /// of a spread hold the same width of text), as shares of the
    /// picture's width (make_leather.py).
    static let padWideFrameInset: CGFloat = 0.0948
    static let padWideGutterHalf: CGFloat = 0.0327

    /// The least room kept on each side of the words for a page of text
    /// that spans `columns` (in points along `area`'s width: the whole area,
    /// or one page of a two-page spread), so they stay on the cream page:
    /// off a fore-edge, inside the iPad open book's printed frame and clear
    /// of its gutter. Zero where nothing is in the way. The two pages of a
    /// spread always get mirrored rooms.
    static func textRoom(in area: CGSize, columns: ClosedRange<CGFloat>, safeTop: CGFloat, safeBottom: CGFloat, openBook: Bool = true) -> (left: CGFloat, right: CGFloat) {
        let art = Self.art(for: area, openBook: openBook)
        let frame = artFrame(in: area, safeTop: safeTop, safeBottom: safeBottom, openBook: openBook)
        let reachesRight = columns.upperBound >= area.width - 0.5
        switch art {
        case .tall:
            return (0, reachesRight ? foreEdge + foreEdgeGap : 0)
        case .wide:
            return (0, 0)
        case .single:
            // Centred, so its page is as far in on both sides.
            let inset = (frame.minX + frame.width * art.page.left + foreEdgeGap).rounded(.up)
            let side = (area.width - (frame.minX + frame.width * art.page.right) + foreEdgeGap).rounded(.up)
            return (max(0, inset - columns.lowerBound), max(0, side - (area.width - columns.upperBound)))
        case .padTall:
            let pageRight = frame.minX + frame.width * art.page.right
            return (0, reachesRight ? (area.width - pageRight + foreEdgeGap).rounded(.up) : 0)
        case .padWide:
            // The picture is centred, so its frame is as far in on both sides.
            let outer = (frame.minX + frame.width * padWideFrameInset + foreEdgeGap).rounded(.up)
            let gutter = frame.width * padWideGutterHalf + foreEdgeGap
            let middle = area.width / 2
            let spansBoth = columns.lowerBound < area.width * 0.25 && columns.upperBound > area.width * 0.75
            if spansBoth { return (outer, outer) }
            if (columns.lowerBound + columns.upperBound) / 2 < middle {
                return (outer, max(0, columns.upperBound - middle + gutter).rounded())
            }
            return (max(0, middle - columns.lowerBound + gutter).rounded(), outer)
        }
    }

    /// The open books' double rules across the top and foot of their pages,
    /// as shares of the pictures' height (make_leather.py).
    static let wideHeadRuleBottom: CGFloat = 0.0505
    static let wideFootRuleTop: CGFloat = 0.8800
    static let padWideHeadRuleBottom: CGFloat = 0.1489
    static let padWideFootRuleTop: CGFloat = 0.8161
    /// Room kept between a rule (or the iPad page's edge) and the running
    /// head or page number.
    static let ruleGap: CGFloat = 8

    /// The highest the running head may sit: under the open book's rules
    /// at the top of its pages, or under the top of the iPad's tall page,
    /// never on them. Nil on a phone held upright (its page reaches the top).
    static func headTop(in size: CGSize, safeTop: CGFloat, safeBottom: CGFloat, openBook: Bool = true) -> CGFloat? {
        let art = Self.art(for: size, openBook: openBook)
        let share: CGFloat
        switch art {
        case .tall, .single: return nil
        case .wide: share = wideHeadRuleBottom
        case .padWide: share = padWideHeadRuleBottom
        case .padTall: share = art.page.top
        }
        let frame = artFrame(in: size, safeTop: safeTop, safeBottom: safeBottom, openBook: openBook)
        return (frame.minY + frame.height * share + ruleGap).rounded(.up)
    }

    /// The lowest the page number's bottom may reach: above the rules at
    /// the foot of the open book's pages, or above the foot of the iPad's
    /// tall page. Nil on a phone held upright.
    static func footLimit(in size: CGSize, safeTop: CGFloat, safeBottom: CGFloat, openBook: Bool = true) -> CGFloat? {
        let art = Self.art(for: size, openBook: openBook)
        let share: CGFloat
        switch art {
        case .tall, .single: return nil
        case .wide: share = wideFootRuleTop
        case .padWide: share = padWideFootRuleTop
        case .padTall: share = art.page.bottom
        }
        let frame = artFrame(in: size, safeTop: safeTop, safeBottom: safeBottom, openBook: openBook)
        return (frame.minY + frame.height * share - ruleGap).rounded(.down)
    }

    /// The page's frame on the area (in points), for tests and the shade.
    static func pageFrame(in size: CGSize, safeTop: CGFloat, safeBottom: CGFloat, openBook: Bool = true) -> CGRect {
        let frame = artFrame(in: size, safeTop: safeTop, safeBottom: safeBottom, openBook: openBook)
        let page = art(for: size, openBook: openBook).page
        return CGRect(
            x: frame.minX + frame.width * page.left,
            y: frame.minY + frame.height * page.top,
            width: frame.width * (page.right - page.left),
            height: frame.height * (page.bottom - page.top)
        )
    }

    // MARK: Gentle Motion

    /// The glint's cycle: it sweeps down the gilt for `sweep` seconds, then
    /// rests until the cycle ends.
    static let glintPeriod: Double = 11
    static let glintSweep: Double = 4.5

    /// How far down the area the glint is (0 at the top, 1 at the foot), or
    /// nil while it rests. Eased in and out, like light caught as the book
    /// moves a little.
    static func glint(at time: Double) -> CGFloat? {
        let local = time.truncatingRemainder(dividingBy: glintPeriod)
        let phase = local < 0 ? local + glintPeriod : local
        guard phase < glintSweep else { return nil }
        let t = phase / glintSweep
        return CGFloat(t * t * (3 - 2 * t))
    }

    /// The glint's brightness at its centre (0...1): it catches, then fades.
    static func glintStrength(at time: Double) -> CGFloat {
        guard let position = glint(at: time) else { return 0 }
        return CGFloat(sin(Double(position) * .pi))
    }

    /// The candle-warm light over the page: slow breathing with a faint
    /// flicker (0.85...1).
    static func warmth(at time: Double) -> CGFloat {
        let breath = 0.5 + 0.5 * sin(time * 2 * .pi / 7.5)
        let flicker = 0.5 + 0.5 * sin(time * 2 * .pi / 1.9 + 0.8) * sin(time * 2 * .pi / 3.3)
        return CGFloat(0.85 + 0.11 * breath + 0.04 * flicker)
    }

    /// Where the warm light is centred (shares of the area): high on the
    /// left, wandering a little.
    static func lightCentre(at time: Double) -> CGPoint {
        CGPoint(x: 0.22 + 0.04 * sin(time * 2 * .pi / 23), y: 0.16 + 0.03 * sin(time * 2 * .pi / 17 + 1))
    }

    struct Mote: Sendable {
        let x, y, speed, drift, radius, phase: CGFloat
    }

    /// A few motes in the light, drifting slowly.
    static let motes: [Mote] = {
        var random = SeededRandom(seed: 83)
        return (0..<14).map { _ in
            Mote(x: random.next(), y: random.next() * 0.55, speed: 2 + random.next() * 4,
                 drift: 4 + random.next() * 8, radius: 0.7 + random.next() * 0.9, phase: random.next() * .pi * 2)
        }
    }()

    /// A mote's place (in points) and opacity at `time`: rising slowly
    /// through the light and wrapping, brightest near the light's centre.
    static func mote(_ mote: Mote, at time: Double, in size: CGSize) -> (point: CGPoint, opacity: CGFloat) {
        let height = size.height * 0.6
        let travelled = (mote.y * height - CGFloat(time) * mote.speed).truncatingRemainder(dividingBy: height)
        let y = travelled < 0 ? travelled + height : travelled
        let x = mote.x * size.width + mote.drift * CGFloat(sin(time * 0.3 + Double(mote.phase)))
        let centre = lightCentre(at: time)
        let dx = x / max(1, size.width) - centre.x
        let dy = y / max(1, size.height) - centre.y
        let near = max(0, 1 - (dx * dx + dy * dy).squareRoot() / 0.45)
        let twinkle = 0.6 + 0.4 * CGFloat(sin(time * 0.9 + Double(mote.phase)))
        return (CGPoint(x: x, y: y), 0.32 * near * twinkle)
    }
}
