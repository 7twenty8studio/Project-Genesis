package com.genesis.core.domain.theme

import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min

/**
 * Leather Bound (VRS-26, Founders only), as LeatherBound.swift: the reader as
 * the page of a leather-bound Bible. The words sit on the book's cream page,
 * with the gilt page edges showing at its side (the fore-edge on the right of
 * a tall area; gilt on both sides of a wide one, the left page and its
 * mirror).
 *
 * The pictures are drawn from slices: the parts with the gilt and corners at
 * their own scale, and a plain stretch of paper in each page cut or drawn
 * longer so the book fits any width. The words, and the page turns, stay on
 * the cream page ([Book.paper]). Shares are measured from the pictures
 * (Tools/Themes/make_leather.py). Everything here is pure.
 */
object LeatherBound {
    enum class Art(val aspect: Double, val page: Page) {
        /** One page with the gilt fore-edge on its right (1536 × 2752 px). */
        TALL(1536.0 / 2752.0, Page(top = 0.0916, bottom = 0.8452, left = 0.0, right = 0.8757)),
        /** The open book's two pages (2752 × 1536 px). */
        WIDE(2752.0 / 1536.0, Page(top = 0.0143, bottom = 0.9134, left = 0.0342, right = 0.9509)),
    }

    /** The cream page, as shares of the picture. */
    data class Page(val top: Double, val bottom: Double, val left: Double, val right: Double)

    /** One vertical slice of a picture: the shares [from]…[to] of its width drawn across [x]…[xEnd] (dp). [from] > [to] draws it mirrored. */
    data class Slice(val from: Double, val to: Double, val x: Double, val xEnd: Double) {
        val isMirrored: Boolean get() = from > to
    }

    /** A picture laid out on a reading area: its slices side by side, at [y] and [height] (dp). */
    data class Picture(val art: Art, val y: Double, val height: Double, val slices: List<Slice>) {
        /** Where a share of the picture's width lands (the first unmirrored slice holding it). */
        fun x(share: Double): Double? {
            for (slice in slices) {
                if (slice.isMirrored || slice.to <= slice.from || share < slice.from || share > slice.to) continue
                return slice.x + (share - slice.from) / (slice.to - slice.from) * (slice.xEnd - slice.x)
            }
            return null
        }
    }

    /** Leather Bound laid out on a reading area: the picture, and the cream page the text lives in. */
    data class Book(val area: SceneSize, val picture: Picture, val paper: SceneRect, val outerRoom: Double)

    /** How much of the gilt fore-edge shows down the right of a tall area. */
    const val FORE_EDGE = 30.0
    /** Room between the open book's printed rules and the words. */
    const val FORE_EDGE_GAP = 12.0
    /** The inner line of the double rule down each outer side, and the page's outer edge (shares of the wide picture). */
    const val WIDE_OUTER_RULE = 0.0665
    const val WIDE_SHEET_EDGE = 0.0490
    const val WIDE_SHEET_FOOT = 0.9080
    /** The leather around the page: what shows where the picture doesn't reach. */
    const val LEATHER_HEX = 0x34201A

    fun usesWide(size: SceneSize): Boolean = size.height > 0 && size.width >= size.height

    /**
     * Where the page's top and bottom go: the top just under the status bar,
     * so the running head is on the page; the bottom low enough that the page
     * number is on it too, with a strip of leather under the gesture bar.
     */
    fun pageSpan(size: SceneSize, safeTop: Double, safeBottom: Double): ClosedFloatingPointRange<Double> {
        val top = max(0.0, safeTop) + 4
        val bottom = size.height - max(0.0, safeBottom) * 0.4
        return top..max(top + 1, bottom)
    }

    /**
     * Slices that fill [width] from [x]: [lead] and [tail] at the picture's own
     * scale ([unit] dp for its whole width), [flex] (plain paper) cut to its
     * middle or drawn longer to make up the rest; where even [lead] and [tail]
     * don't fit, they're scaled down together. [squeezes]: a [flex] too long
     * is drawn narrower instead of cut.
     */
    fun strip(
        lead: ClosedFloatingPointRange<Double>,
        flex: ClosedFloatingPointRange<Double>,
        tail: ClosedFloatingPointRange<Double>,
        x: Double,
        width: Double,
        unit: Double,
        squeezes: Boolean = false,
    ): List<Slice> {
        if (!width.isFinite() || !unit.isFinite() || !x.isFinite() || width <= 0.01 || unit <= 0) return emptyList()
        val leadWidth = (lead.endInclusive - lead.start) * unit
        val tailWidth = (tail.endInclusive - tail.start) * unit
        val flexNatural = (flex.endInclusive - flex.start) * unit
        val flexWidth = width - leadWidth - tailWidth
        val slices = if (flexWidth >= flexNatural || (squeezes && flexWidth >= 0)) {
            listOf(
                Slice(lead.start, lead.endInclusive, x, x + leadWidth),
                Slice(flex.start, flex.endInclusive, x + leadWidth, x + leadWidth + flexWidth),
                Slice(tail.start, tail.endInclusive, x + leadWidth + flexWidth, x + width),
            )
        } else if (flexWidth >= 0) {
            val middle = (flex.start + flex.endInclusive) / 2
            val half = flexWidth / unit / 2
            listOf(
                Slice(lead.start, lead.endInclusive, x, x + leadWidth),
                Slice(middle - half, middle + half, x + leadWidth, x + leadWidth + flexWidth),
                Slice(tail.start, tail.endInclusive, x + leadWidth + flexWidth, x + width),
            )
        } else {
            val scale = width / max(1.0, leadWidth + tailWidth)
            listOf(
                Slice(lead.start, lead.endInclusive, x, x + leadWidth * scale),
                Slice(tail.start, tail.endInclusive, x + leadWidth * scale, x + width),
            )
        }
        return slices.filter { it.xEnd - it.x > 0.01 && kotlin.math.abs(it.to - it.from) > 0.0001 }
    }

    /** Leather Bound on a reading area of [size] dp, with the system bars' [safeTop] and [safeBottom]. */
    fun book(size: SceneSize, safeTop: Double, safeBottom: Double): Book {
        val span = pageSpan(size, safeTop, safeBottom)
        val spanHeight = span.endInclusive - span.start
        if (!usesWide(size)) {
            // One page, the fore-edge on the right: the page reaches the left edge, and gilt shows past its right side.
            val art = Art.TALL
            val page = art.page
            val height = spanHeight / (page.bottom - page.top)
            val unit = height * art.aspect
            val pageRight = max(0.0, size.width - FORE_EDGE)
            val slices = strip(0.10..0.30, 0.30..0.62, 0.62..1.0, x = 0.0, width = pageRight + (1 - page.right) * unit, unit = unit)
            val picture = Picture(art, span.start - page.top * height, height, slices)
            val paper = SceneRect(0.0, span.start + 1, pageRight, max(0.0, spanHeight - 2))
            return Book(size, picture, paper, outerRoom = 0.0)
        }
        // A wide area: the left page with its mirror image, gilt both sides and no gutter.
        val art = Art.WIDE
        val page = art.page
        val height = spanHeight / (page.bottom - page.top)
        val unit = height * art.aspect
        val left = strip(0.0..0.12, 0.12..0.40, 0.40..0.40, x = 0.0, width = size.width / 2, unit = unit, squeezes = true)
        val slices = left + left.reversed().map { Slice(it.to, it.from, size.width - it.xEnd, size.width - it.x) }
        val picture = Picture(art, span.start - page.top * height, height, slices)
        val side = ceil(picture.x(WIDE_SHEET_EDGE) ?: picture.x(page.left) ?: 0.0)
        val foot = min(span.endInclusive, floor(picture.y + height * WIDE_SHEET_FOOT))
        val paper = SceneRect(side, span.start, max(0.0, size.width - side * 2), max(0.0, foot - span.start))
        val rule = picture.x(WIDE_OUTER_RULE) ?: side
        return Book(size, picture, paper, outerRoom = ceil(rule - side + FORE_EDGE_GAP))
    }

    // Gentle Motion (as LeatherBound.swift): a candle-warm light breathing
    // high on the page with a few motes in it, and now and then a glint of
    // light running down the gilt edges.

    /** The glint's cycle: it sweeps down the gilt for [GLINT_SWEEP] seconds, then rests until the cycle ends. */
    const val GLINT_PERIOD = 11.0
    const val GLINT_SWEEP = 4.5

    /** How far down the area the glint is (0 at the top, 1 at the foot), or null while it rests; eased in and out. */
    fun glint(time: Double): Double? {
        val local = time % GLINT_PERIOD
        val phase = if (local < 0) local + GLINT_PERIOD else local
        if (phase >= GLINT_SWEEP) return null
        val t = phase / GLINT_SWEEP
        return t * t * (3 - 2 * t)
    }

    /** The glint's brightness at its centre (0..1): it catches, then fades. */
    fun glintStrength(time: Double): Double = glint(time)?.let { kotlin.math.sin(it * kotlin.math.PI) } ?: 0.0

    /** The candle-warm light over the page: slow breathing with a faint flicker (0.85..1). */
    fun warmth(time: Double): Double {
        val breath = 0.5 + 0.5 * kotlin.math.sin(time * 2 * kotlin.math.PI / 7.5)
        val flicker = 0.5 + 0.5 * kotlin.math.sin(time * 2 * kotlin.math.PI / 1.9 + 0.8) * kotlin.math.sin(time * 2 * kotlin.math.PI / 3.3)
        return 0.85 + 0.11 * breath + 0.04 * flicker
    }

    /** Where the warm light is centred (shares of the area): high on the left, wandering a little. */
    fun lightCentre(time: Double): Pair<Double, Double> = Pair(
        0.22 + 0.04 * kotlin.math.sin(time * 2 * kotlin.math.PI / 23),
        0.16 + 0.03 * kotlin.math.sin(time * 2 * kotlin.math.PI / 17 + 1),
    )

    data class Mote(val x: Double, val y: Double, val speed: Double, val drift: Double, val radius: Double, val phase: Double)

    /** A mote's place (in dp) and opacity at a moment. */
    data class MoteState(val x: Double, val y: Double, val opacity: Double)

    /** A few motes in the light, drifting slowly. */
    val motes: List<Mote> by lazy {
        val random = SeededRandom(83)
        List(14) {
            Mote(
                x = random.next(), y = random.next() * 0.55, speed = 2 + random.next() * 4,
                drift = 4 + random.next() * 8, radius = 0.7 + random.next() * 0.9, phase = random.next() * kotlin.math.PI * 2,
            )
        }
    }

    /** A mote rising slowly through the light and wrapping, brightest near the light's centre. */
    fun mote(mote: Mote, time: Double, size: SceneSize): MoteState {
        val height = size.height * 0.6
        val travelled = if (height > 0) (mote.y * height - time * mote.speed) % height else 0.0
        val y = if (travelled < 0) travelled + height else travelled
        val x = mote.x * size.width + mote.drift * kotlin.math.sin(time * 0.3 + mote.phase)
        val (cx, cy) = lightCentre(time)
        val dx = x / max(1.0, size.width) - cx
        val dy = y / max(1.0, size.height) - cy
        val near = max(0.0, 1 - kotlin.math.sqrt(dx * dx + dy * dy) / 0.45)
        val twinkle = 0.6 + 0.4 * kotlin.math.sin(time * 0.9 + mote.phase)
        return MoteState(x, y, 0.32 * near * twinkle)
    }
}
