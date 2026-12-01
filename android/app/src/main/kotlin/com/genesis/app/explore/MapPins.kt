package com.genesis.app.explore

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.DashPathEffect
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Typeface
import com.genesis.core.domain.study.PlaceSummary
import com.google.android.gms.maps.model.BitmapDescriptor
import com.google.android.gms.maps.model.BitmapDescriptorFactory
import kotlin.math.PI
import kotlin.math.ln
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.tan

/**
 * The map's pins, drawn like the iPhone's (MapKit's Marker): a round balloon
 * in the certainty's colour with a white mark for the kind of place
 * (BibleMapView's PlaceSummary.symbol: a city's buildings, a mountain,
 * waves, a folded map, columns, a dashed island, a pin; an uncertain place a
 * question mark) or a journey stop's number. Where balloons would cover each
 * other, the less mentioned places shrink to small dots, as MapKit does, and
 * grow back as you zoom in.
 */
internal enum class PinGlyph { CITY, MOUNTAIN, WATER, REGION, LANDMARK, ISLAND, PIN, QUESTION }

internal val PlaceSummary.pinGlyph: PinGlyph
    get() = if (certainty == com.genesis.core.domain.study.PlaceCertainty.UNCERTAIN) PinGlyph.QUESTION else when (kind) {
        "City" -> PinGlyph.CITY
        "Mountain", "Valley" -> PinGlyph.MOUNTAIN
        "Water" -> PinGlyph.WATER
        "Region" -> PinGlyph.REGION
        "Landmark" -> PinGlyph.LANDMARK
        "Island" -> PinGlyph.ISLAND
        else -> PinGlyph.PIN
    }

/** What a pin shows: a kind of place, or a journey stop's number. */
internal sealed interface PinMark {
    data class Glyph(val glyph: PinGlyph) : PinMark
    data class Number(val number: Int) : PinMark
}

/** Builds and keeps the pin pictures (one per mark, colour and size). */
internal class PinIcons(private val density: Float) {
    private val cache = HashMap<String, BitmapDescriptor>()

    fun balloon(mark: PinMark, color: Int, selected: Boolean): BitmapDescriptor =
        cache.getOrPut("b$mark$color$selected") { BitmapDescriptorFactory.fromBitmap(drawBalloon(mark, color, if (selected) 1.3f else 1f)) }

    fun dot(color: Int): BitmapDescriptor = cache.getOrPut("d$color") { BitmapDescriptorFactory.fromBitmap(drawDot(color)) }

    private fun drawDot(color: Int): Bitmap {
        val size = (13 * density).toInt()
        val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val c = size / 2f
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        paint.color = 0x33000000
        canvas.drawCircle(c, c + density * 0.6f, c - density * 0.6f, paint)
        paint.color = 0xFFFFFFFF.toInt()
        canvas.drawCircle(c, c, c - density * 1f, paint)
        paint.color = color
        canvas.drawCircle(c, c, c - density * 2.6f, paint)
        return bitmap
    }

    private fun drawBalloon(mark: PinMark, color: Int, scale: Float): Bitmap {
        val d = density * scale
        val width = (34 * d).toInt()
        val height = (43 * d).toInt()
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val cx = width / 2f
        val radius = 15 * d
        val cy = 2 * d + radius
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)

        // A soft shadow under the balloon, then the balloon: a circle drawn down to a point.
        fun balloon(dy: Float): Path = Path().apply {
            addCircle(cx, cy + dy, radius, Path.Direction.CW)
            moveTo(cx - radius * 0.55f, cy + dy + radius * 0.8f)
            lineTo(cx, cy + dy + radius + 9 * d)
            lineTo(cx + radius * 0.55f, cy + dy + radius * 0.8f)
            close()
        }
        paint.color = 0x2E000000
        canvas.drawPath(balloon(1.2f * d), paint)
        paint.color = color
        canvas.drawPath(balloon(0f), paint)

        val ink = Paint(Paint.ANTI_ALIAS_FLAG).apply { this.color = 0xFFFFFFFF.toInt() }
        when (mark) {
            is PinMark.Number -> drawText(canvas, mark.number.toString(), cx, cy, 14 * d, ink)
            is PinMark.Glyph -> drawGlyph(canvas, mark.glyph, cx, cy, 15 * d, d, ink, color)
        }
        return bitmap
    }

    private fun drawText(canvas: Canvas, text: String, cx: Float, cy: Float, size: Float, ink: Paint) {
        ink.textSize = size
        ink.typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
        ink.textAlign = Paint.Align.CENTER
        val bounds = android.graphics.Rect()
        ink.getTextBounds(text, 0, text.length, bounds)
        canvas.drawText(text, cx, cy - bounds.exactCenterY(), ink)
    }

    /** The marks, after SF Symbols, in a box `g` wide centred on (cx, cy). */
    private fun drawGlyph(canvas: Canvas, glyph: PinGlyph, cx: Float, cy: Float, g: Float, d: Float, ink: Paint, fill: Int) {
        val l = cx - g / 2
        val t = cy - g / 2
        fun x(f: Float) = l + g * f
        fun y(f: Float) = t + g * f
        val stroke = Paint(ink).apply {
            style = Paint.Style.STROKE
            strokeWidth = 1.7f * d
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }
        val hole = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = fill }
        when (glyph) {
            PinGlyph.CITY -> {
                canvas.drawRoundRect(RectF(x(0.08f), y(0.12f), x(0.5f), y(0.92f)), d, d, ink)
                canvas.drawRoundRect(RectF(x(0.56f), y(0.38f), x(0.92f), y(0.92f)), d, d, ink)
                for (row in 0 until 3) for (col in 0 until 2) {
                    val wx = x(0.16f + col * 0.17f)
                    val wy = y(0.22f + row * 0.2f)
                    canvas.drawRect(wx, wy, wx + g * 0.09f, wy + g * 0.1f, hole)
                }
                for (row in 0 until 2) {
                    val wy = y(0.48f + row * 0.2f)
                    canvas.drawRect(x(0.7f), wy, x(0.79f), wy + g * 0.1f, hole)
                }
            }
            PinGlyph.MOUNTAIN -> {
                canvas.drawPath(Path().apply { moveTo(x(0.02f), y(0.88f)); lineTo(x(0.38f), y(0.2f)); lineTo(x(0.74f), y(0.88f)); close() }, ink)
                canvas.drawPath(Path().apply { moveTo(x(0.42f), y(0.88f)); lineTo(x(0.68f), y(0.4f)); lineTo(x(0.98f), y(0.88f)); close() }, ink)
            }
            PinGlyph.WATER -> for (row in 0 until 3) {
                val base = y(0.24f + row * 0.26f)
                val wave = Path()
                val steps = 24
                for (i in 0..steps) {
                    val f = i / steps.toFloat()
                    val px = x(0.06f + 0.88f * f)
                    val py = base + (sin(f * 2 * PI * 1.5) * g * 0.07f).toFloat()
                    if (i == 0) wave.moveTo(px, py) else wave.lineTo(px, py)
                }
                canvas.drawPath(wave, stroke)
            }
            PinGlyph.REGION -> {
                val map = Path().apply {
                    moveTo(x(0.06f), y(0.2f)); lineTo(x(0.36f), y(0.08f)); lineTo(x(0.64f), y(0.2f)); lineTo(x(0.94f), y(0.08f))
                    lineTo(x(0.94f), y(0.8f)); lineTo(x(0.64f), y(0.92f)); lineTo(x(0.36f), y(0.8f)); lineTo(x(0.06f), y(0.92f)); close()
                }
                canvas.drawPath(map, stroke)
                canvas.drawLine(x(0.36f), y(0.08f), x(0.36f), y(0.8f), stroke)
                canvas.drawLine(x(0.64f), y(0.2f), x(0.64f), y(0.92f), stroke)
            }
            PinGlyph.LANDMARK -> {
                canvas.drawPath(Path().apply { moveTo(x(0.5f), y(0.04f)); lineTo(x(0.96f), y(0.3f)); lineTo(x(0.04f), y(0.3f)); close() }, ink)
                for (i in 0 until 3) canvas.drawRect(x(0.16f + i * 0.28f), y(0.38f), x(0.28f + i * 0.28f), y(0.78f), ink)
                canvas.drawRect(x(0.04f), y(0.84f), x(0.96f), y(0.96f), ink)
            }
            PinGlyph.ISLAND -> {
                val dashed = Paint(stroke).apply { pathEffect = DashPathEffect(floatArrayOf(2.6f * d, 2.4f * d), 0f) }
                canvas.drawCircle(cx, cy, g * 0.42f, dashed)
            }
            PinGlyph.PIN -> {
                canvas.drawCircle(cx, y(0.3f), g * 0.24f, ink)
                canvas.drawLine(cx, y(0.5f), cx, y(0.94f), stroke)
            }
            PinGlyph.QUESTION -> drawText(canvas, "?", cx, cy, 15 * d, ink)
        }
    }
}

/**
 * Which places get a full balloon at this zoom: the most mentioned first,
 * each kept clear of the balloons already placed by `spacing` (in the map's
 * dp at that zoom, Web Mercator); the rest are dots. Pure.
 */
internal fun balloonPlaces(places: List<PlaceSummary>, zoom: Float, spacing: Double = 30.0): Set<Int> {
    val scale = 256.0 * 2.0.pow(zoom.toDouble())
    val kept = ArrayList<Pair<Double, Double>>()
    val ids = HashSet<Int>()
    for (place in places.sortedByDescending { it.verseCount }) {
        val lat = place.latitude ?: continue
        val lon = place.longitude ?: continue
        val px = (lon + 180.0) / 360.0 * scale
        val rad = lat.coerceIn(-85.0, 85.0) * PI / 180.0
        val py = (1.0 - ln(tan(rad) + 1.0 / kotlin.math.cos(rad)) / PI) / 2.0 * scale
        if (kept.none { (kx, ky) -> (kx - px) * (kx - px) + (ky - py) * (ky - py) < spacing * spacing }) {
            kept += px to py
            ids += place.id
        }
    }
    return ids
}
