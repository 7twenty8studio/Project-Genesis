import CoreGraphics
import Foundation

/// Leather Bound (VRS-26, Founders only): the reader as the page of an open
/// leather-bound Bible. The words sit on the book's cream page; the tooled
/// leather shows above it, the gilt fore-edge down the right side, and on an
/// area wider than tall (iPad sideways, the open Duo, the two-page spread)
/// the whole open book with its gutter in the middle.
///
/// The pictures are built by Tools/Themes/make_leather.py; the page's bounds
/// below are the ones it prints. With Gentle Motion a glint of light runs
/// slowly down the gilt edges now and then, a candle-warm light breathes over
/// the page, and a few motes drift in it, all under the words. Everything
/// here is pure, so tests and the still agree.
enum LeatherBound {
    static let tallName = "ThemeSceneLeather"
    static let wideName = "ThemeSceneLeatherWide"
    static let tallGiltName = "ThemeSceneLeatherGilt"
    static let wideGiltName = "ThemeSceneLeatherWideGilt"

    /// The tall picture is 1536 × 2752 px, the wide one 2752 × 1536.
    static let tallAspect: CGFloat = 1536.0 / 2752.0
    static let wideAspect: CGFloat = 2752.0 / 1536.0

    /// The cream page, as shares of each picture (make_leather.py).
    struct Page: Sendable {
        let top, bottom, left, right: CGFloat
    }

    /// In the tall picture the page starts at its left edge, under the
    /// facing page's shadow, which has faded by `tallPageStart`.
    static let tallPage = Page(top: 0.0916, bottom: 0.8452, left: 0.0, right: 0.8757)
    static let tallPageStart: CGFloat = 0.05
    static let widePage = Page(top: 0.0143, bottom: 0.9134, left: 0.0342, right: 0.9509)

    /// How much of the gilt fore-edge shows down the right of a tall area.
    static let foreEdge: CGFloat = 22
    /// Room between the fore-edge and the words.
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

    /// The picture's frame on a reading area.
    ///
    /// - Tall: the page fills from the top band to the foot; the picture is
    ///   held to the right so a strip of the gilt fore-edge (`foreEdge`)
    ///   shows there, and it's stretched sideways, if it must be, so the
    ///   page still reaches the left edge (an iPad held upright).
    /// - Wide: the open book, centred so the gutter is in the middle, wide
    ///   enough to cover the area.
    static func artFrame(in size: CGSize, safeTop: CGFloat, safeBottom: CGFloat) -> CGRect {
        let span = pageSpan(in: size, safeTop: safeTop, safeBottom: safeBottom)
        if usesWide(size) {
            let page = widePage
            let height = (span.upperBound - span.lowerBound) / (page.bottom - page.top)
            let width = max(height * wideAspect, size.width)
            return CGRect(x: (size.width - width) / 2, y: span.lowerBound - page.top * height, width: width, height: height)
        }
        let page = tallPage
        let height = (span.upperBound - span.lowerBound) / (page.bottom - page.top)
        let pageRight = size.width - foreEdge
        let width = max(height * tallAspect, pageRight / (page.right - tallPageStart))
        return CGRect(x: pageRight - page.right * width, y: span.lowerBound - page.top * height, width: width, height: height)
    }

    /// Room kept on the right of a tall area's text, so the words stay on
    /// the page and off the fore-edge. None on a wide area.
    static func rightRoom(in size: CGSize) -> CGFloat {
        usesWide(size) ? 0 : foreEdge + foreEdgeGap
    }

    /// The open book's double rules across the top and foot of its pages,
    /// as shares of the wide picture's height (make_leather.py). The tall
    /// page has none.
    static let wideHeadRuleBottom: CGFloat = 0.0505
    static let wideFootRuleTop: CGFloat = 0.8800
    /// Room kept between a rule and the running head or page number.
    static let ruleGap: CGFloat = 8

    /// The highest the running head may sit on a wide area: under the
    /// book's rules at the top of its pages, never on them. Nil on a tall
    /// area (no rules there).
    static func headTop(in size: CGSize, safeTop: CGFloat, safeBottom: CGFloat) -> CGFloat? {
        guard usesWide(size) else { return nil }
        let art = artFrame(in: size, safeTop: safeTop, safeBottom: safeBottom)
        return (art.minY + art.height * wideHeadRuleBottom + ruleGap).rounded(.up)
    }

    /// The lowest the page number's bottom may reach on a wide area: above
    /// the rules at the foot of its pages. Nil on a tall area.
    static func footLimit(in size: CGSize, safeTop: CGFloat, safeBottom: CGFloat) -> CGFloat? {
        guard usesWide(size) else { return nil }
        let art = artFrame(in: size, safeTop: safeTop, safeBottom: safeBottom)
        return (art.minY + art.height * wideFootRuleTop - ruleGap).rounded(.down)
    }

    /// The page's frame on the area (in points), for tests and the shade.
    static func pageFrame(in size: CGSize, safeTop: CGFloat, safeBottom: CGFloat) -> CGRect {
        let art = artFrame(in: size, safeTop: safeTop, safeBottom: safeBottom)
        let page = usesWide(size) ? widePage : tallPage
        return CGRect(
            x: art.minX + art.width * page.left,
            y: art.minY + art.height * page.top,
            width: art.width * (page.right - page.left),
            height: art.height * (page.bottom - page.top)
        )
    }

    // MARK: Gentle Motion

    /// The glint's cycle: it sweeps down the gilt for `sweep` seconds, then
    /// rests until the cycle ends.
    static let glintPeriod: Double = 6
    static let glintSweep: Double = 3.5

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
    /// flicker (0.7...1), strong enough to see (owner, 30 November 2026).
    static func warmth(at time: Double) -> CGFloat {
        let breath = 0.5 + 0.5 * sin(time * 2 * .pi / 7.5)
        let flicker = 0.5 + 0.5 * sin(time * 2 * .pi / 1.9 + 0.8) * sin(time * 2 * .pi / 3.3)
        return CGFloat(0.70 + 0.22 * breath + 0.08 * flicker)
    }

    /// Where the warm light is centred (shares of the area): high on the
    /// left, wandering a little.
    static func lightCentre(at time: Double) -> CGPoint {
        CGPoint(x: 0.22 + 0.04 * sin(time * 2 * .pi / 23), y: 0.16 + 0.03 * sin(time * 2 * .pi / 17 + 1))
    }

    struct Mote: Sendable {
        let x, y, speed, drift, radius, phase: CGFloat
    }

    /// The brightest a mote gets, near the light's centre.
    static let maxMoteOpacity: CGFloat = 0.55

    /// Motes in the light, drifting slowly.
    static let motes: [Mote] = {
        var random = SeededRandom(seed: 83)
        return (0..<22).map { _ in
            Mote(x: random.next(), y: random.next() * 0.55, speed: 2 + random.next() * 4,
                 drift: 4 + random.next() * 8, radius: 1.2 + random.next() * 1.4, phase: random.next() * .pi * 2)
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
        return (CGPoint(x: x, y: y), maxMoteOpacity * near * twinkle)
    }
}
