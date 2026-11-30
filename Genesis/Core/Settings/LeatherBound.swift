import CoreGraphics
import Foundation

/// Leather Bound (VRS-26, Founders only): the reader as the page of an open
/// leather-bound Bible. The words sit on the book's cream page, with the
/// gilt page edges showing at its sides; on an area wider than tall (iPad
/// sideways, the open Duo, the two-page spread) the open book with its
/// gutter in the middle, or one page with gilt on both sides where the
/// text is one column (scrolling, the spread turned off).
///
/// The pictures are drawn from slices (`Picture`): the parts with the gilt,
/// rules, corners and gutter always at their own scale, and a plain stretch
/// of paper in each page drawn longer, or shorter (cut on the tall page;
/// narrower on the open book, whose page edges curve and would break where
/// cut), so the book fits any width. The words, and the page turns, stay on the
/// cream page (`Book.paper`): the pages are laid out inside it, so a curl
/// lifts only the page and a slide or scroll never leaves it.
///
/// The pictures are built by Tools/Themes/make_leather.py; the shares below
/// are measured from them. With Gentle Motion a glint of light runs slowly
/// down the gilt edges now and then, a candle-warm light breathes over the
/// page, and a few motes drift in it, all under the words. Everything here
/// is pure, so tests and the still agree.
enum LeatherBound {
    static let tallName = "ThemeSceneLeather"

    enum Art: Sendable {
        /// One page with the gilt fore-edge on its right (1536 × 2752 px).
        case tall
        /// The open book's two pages (2752 × 1536 px).
        case wide

        var name: String { self == .tall ? "ThemeSceneLeather" : "ThemeSceneLeatherWide" }
        var giltName: String { name + "Gilt" }
        var aspect: CGFloat { self == .tall ? 1536.0 / 2752.0 : 2752.0 / 1536.0 }
        /// The cream page, as shares of the picture (make_leather.py). The
        /// open book's is both pages together.
        var page: Page {
            self == .tall
                ? Page(top: 0.0916, bottom: 0.8452, left: 0.0, right: 0.8757)
                : Page(top: 0.0143, bottom: 0.9134, left: 0.0342, right: 0.9509)
        }
    }

    struct Page: Sendable, Equatable {
        let top, bottom, left, right: CGFloat
    }

    /// One vertical slice of a picture: the shares `from`...`to` of its
    /// width drawn across `x` (points). `from` > `to` draws it mirrored.
    struct Slice: Sendable, Equatable {
        let from, to: CGFloat
        let x: ClosedRange<CGFloat>

        var isMirrored: Bool { from > to }
    }

    /// A picture laid out on a reading area: its slices side by side, at
    /// `y` and `height` (points).
    struct Picture: Sendable, Equatable {
        let art: Art
        let y: CGFloat
        let height: CGFloat
        let slices: [Slice]

        /// Where a share of the picture's width lands (the first unmirrored
        /// slice holding it).
        func x(of share: CGFloat) -> CGFloat? {
            for slice in slices where !slice.isMirrored && share >= slice.from && share <= slice.to && slice.to > slice.from {
                return slice.x.lowerBound + (share - slice.from) / (slice.to - slice.from) * (slice.x.upperBound - slice.x.lowerBound)
            }
            return nil
        }

        /// Everything it covers (the leftmost slice to the rightmost).
        var frame: CGRect {
            let minX = slices.map(\.x.lowerBound).min() ?? 0
            let maxX = slices.map(\.x.upperBound).max() ?? 0
            return CGRect(x: minX, y: y, width: maxX - minX, height: height)
        }
    }

    /// Leather Bound laid out on a reading area: the picture, the cream page
    /// the pages of text live in, and the room the words keep inside it.
    struct Book: Sendable, Equatable {
        /// The whole reading area and its safe area's top and bottom.
        let area: CGSize
        let safeTop: CGFloat
        let safeBottom: CGFloat
        let openBook: Bool
        let picture: Picture
        /// The cream page (both pages of the open book), in the area. Pages
        /// of text are laid out, turned and scrolled only inside it.
        let paper: CGRect
        /// The highest the running head may sit and the lowest the page
        /// number may reach (in the area): inside the open book's rules.
        /// Nil on a tall area, whose page has none.
        let headTop: CGFloat?
        let footLimit: CGFloat?
        /// Room kept between the paper's outer sides and the words (off the
        /// printed rules), and on each page's side at the gutter.
        let outerRoom: CGFloat
        let gutterRoom: CGFloat

        /// The paper's place in the area as insets.
        var insets: (top: CGFloat, left: CGFloat, bottom: CGFloat, right: CGFloat) {
            (paper.minY, paper.minX, area.height - paper.maxY, area.width - paper.maxX)
        }
    }

    /// How much of the gilt fore-edge shows down the right of a tall area
    /// (wide enough for the glint to read on a phone).
    static let foreEdge: CGFloat = 30
    /// Room between the open book's printed rules or gutter and the words.
    static let foreEdgeGap: CGFloat = 12

    static func usesWide(_ size: CGSize) -> Bool {
        size.height > 0 && size.width >= size.height
    }

    /// Where the page's top and bottom go: the top just under the status
    /// bar's band, so the running head is on the page; the bottom low enough
    /// that the page number is on it too, with a strip of leather under the
    /// home indicator.
    static func pageSpan(in size: CGSize, safeTop: CGFloat, safeBottom: CGFloat) -> ClosedRange<CGFloat> {
        let top = max(0, safeTop) + 4
        let bottom = size.height - max(0, safeBottom) * 0.4
        return top...max(top + 1, bottom)
    }

    /// Slices that fill `width` from `x`: `lead` and `tail` at the picture's
    /// own scale (`unit` points for its whole width), `flex` (plain paper)
    /// cut to its middle or drawn longer to make up the rest. Where even
    /// `lead` and `tail` don't fit, they're scaled down to fit together.
    /// `squeezes`: a `flex` too long is drawn narrower instead of cut, so
    /// lines running across it (the open book's page edges and rules,
    /// which curve) carry on without a break.
    static func strip(lead: ClosedRange<CGFloat>, flex: ClosedRange<CGFloat>, tail: ClosedRange<CGFloat>, x: CGFloat, width: CGFloat, unit: CGFloat, squeezes: Bool = false) -> [Slice] {
        // Nothing to fill (a view not laid out yet, such as a page
        // curl's moving scene on its first pass): no slices, never a
        // backwards range.
        guard width.isFinite, unit.isFinite, x.isFinite, width > 0.01, unit > 0 else { return [] }
        let leadWidth = (lead.upperBound - lead.lowerBound) * unit
        let tailWidth = (tail.upperBound - tail.lowerBound) * unit
        let flexNatural = (flex.upperBound - flex.lowerBound) * unit
        let flexWidth = width - leadWidth - tailWidth
        var slices: [Slice]
        if flexWidth >= flexNatural || (squeezes && flexWidth >= 0) {
            slices = [
                Slice(from: lead.lowerBound, to: lead.upperBound, x: x...(x + leadWidth)),
                Slice(from: flex.lowerBound, to: flex.upperBound, x: (x + leadWidth)...(x + leadWidth + flexWidth)),
                Slice(from: tail.lowerBound, to: tail.upperBound, x: (x + leadWidth + flexWidth)...(x + width)),
            ]
        } else if flexWidth >= 0 {
            let middle = (flex.lowerBound + flex.upperBound) / 2
            let half = flexWidth / unit / 2
            slices = [
                Slice(from: lead.lowerBound, to: lead.upperBound, x: x...(x + leadWidth)),
                Slice(from: middle - half, to: middle + half, x: (x + leadWidth)...(x + leadWidth + flexWidth)),
                Slice(from: tail.lowerBound, to: tail.upperBound, x: (x + leadWidth + flexWidth)...(x + width)),
            ]
        } else {
            let scale = width / max(1, leadWidth + tailWidth)
            slices = [
                Slice(from: lead.lowerBound, to: lead.upperBound, x: x...(x + leadWidth * scale)),
                Slice(from: tail.lowerBound, to: tail.upperBound, x: (x + leadWidth * scale)...(x + width)),
            ]
        }
        return slices.filter { $0.x.upperBound - $0.x.lowerBound > 0.01 && abs($0.to - $0.from) > 0.0001 }
    }

    /// The open book's printed rules (shares of the wide picture): the
    /// inner line of the double rule down each outer side, and the rules
    /// across the top and foot of its pages.
    static let wideOuterRule: CGFloat = 0.0665
    static let wideHeadRuleBottom: CGFloat = 0.0505
    static let wideFootRuleTop: CGFloat = 0.8800
    /// The cream page itself (shares of the wide picture): its outer edge,
    /// where the stacked gilt page edges begin (the right page mirrors
    /// it), and its foot, above the stacked edges under it. A page turn
    /// lifts only this one sheet, never the gilt block beside or under it.
    static let wideSheetEdge: CGFloat = 0.0490
    static let wideSheetFoot: CGFloat = 0.9080
    /// Where the gutter's shadow begins on the left page (mirrored on the right).
    static let wideGutterShade: CGFloat = 0.465
    /// Room kept between a rule and the running head or page number.
    static let ruleGap: CGFloat = 8

    /// Leather Bound on a reading area. `openBook`: the area shows two pages
    /// of text (the spread), so the open book with its gutter; otherwise a
    /// wide area shows one page with gilt on both sides.
    static func book(in size: CGSize, safeTop: CGFloat, safeBottom: CGFloat, openBook: Bool) -> Book {
        let span = pageSpan(in: size, safeTop: safeTop, safeBottom: safeBottom)
        guard usesWide(size) else {
            // One page, the fore-edge on the right: the page reaches the
            // left edge, and a strip of gilt shows past its right side.
            let art = Art.tall
            let page = art.page
            let height = (span.upperBound - span.lowerBound) / (page.bottom - page.top)
            let unit = height * art.aspect
            let pageRight = max(0, size.width - foreEdge)
            let slices = strip(lead: 0.10...0.30, flex: 0.30...0.62, tail: 0.62...1.0, x: 0, width: pageRight + (1 - page.right) * unit, unit: unit)
            let picture = Picture(art: art, y: span.lowerBound - page.top * height, height: height, slices: slices)
            // A point in from the page's top and foot, so a curl never
            // lifts the edge of the leather or the pages under it.
            let paper = CGRect(x: 0, y: span.lowerBound + 1, width: pageRight, height: max(0, span.upperBound - span.lowerBound - 2))
            return Book(area: size, safeTop: safeTop, safeBottom: safeBottom, openBook: false, picture: picture, paper: paper,
                        headTop: nil, footLimit: nil, outerRoom: 0, gutterRoom: 0)
        }
        let art = Art.wide
        let page = art.page
        let height = (span.upperBound - span.lowerBound) / (page.bottom - page.top)
        let unit = height * art.aspect
        let half = (size.width / 2).rounded(.down)
        let slices: [Slice]
        if openBook {
            slices = strip(lead: 0...0.12, flex: 0.12...0.40, tail: 0.40...0.5, x: 0, width: half, unit: unit, squeezes: true)
                + strip(lead: 0.5...0.60, flex: 0.60...0.88, tail: 0.88...1.0, x: half, width: size.width - half, unit: unit, squeezes: true)
        } else {
            // The left page with its mirror image: gilt both sides, no
            // gutter, and no seam where the two meet.
            let left = strip(lead: 0...0.12, flex: 0.12...0.40, tail: 0.40...0.40, x: 0, width: size.width / 2, unit: unit, squeezes: true)
            slices = left + left.reversed().map {
                Slice(from: $0.to, to: $0.from, x: (size.width - $0.x.upperBound)...(size.width - $0.x.lowerBound))
            }
        }
        let picture = Picture(art: art, y: span.lowerBound - page.top * height, height: height, slices: slices)
        // The one sheet on top: in from the stacked gilt edges on both
        // sides (the right side mirrors the left) and above those under
        // its foot, so a turning page is a single page.
        let side = (picture.x(of: wideSheetEdge) ?? picture.x(of: page.left) ?? 0).rounded(.up)
        let foot = min(span.upperBound, (picture.y + height * wideSheetFoot).rounded(.down))
        let paper = CGRect(x: side, y: span.lowerBound, width: max(0, size.width - side * 2), height: max(0, foot - span.lowerBound))
        let rule = picture.x(of: wideOuterRule) ?? side
        let gutter = picture.x(of: wideGutterShade) ?? half
        return Book(
            area: size, safeTop: safeTop, safeBottom: safeBottom, openBook: openBook, picture: picture, paper: paper,
            headTop: (picture.y + height * wideHeadRuleBottom + ruleGap).rounded(.up),
            footLimit: (picture.y + height * wideFootRuleTop - ruleGap).rounded(.down),
            outerRoom: (rule - side + foreEdgeGap).rounded(.up),
            gutterRoom: openBook ? (half - gutter + foreEdgeGap).rounded(.up) : 0
        )
    }

    /// The picture's whole frame on a reading area (the spread's open book).
    static func artFrame(in size: CGSize, safeTop: CGFloat, safeBottom: CGFloat) -> CGRect {
        book(in: size, safeTop: safeTop, safeBottom: safeBottom, openBook: true).picture.frame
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
