package com.genesis.app.reader

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.genesis.core.domain.theme.ReaderTheme
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

/**
 * The small marks on the theme picker's swatches, as the SF Symbols iOS
 * shows (ReaderSettingsSheet.seasonSymbol): a calendar for Seasons, a leaf,
 * a snowflake, a blossom, the sun, sparkles for Starlight, a tree, waves, a
 * flame and a closed book. Drawn, so the app needs no icon library.
 */
internal enum class ThemeGlyph { CALENDAR, LEAF, SNOWFLAKE, BLOSSOM, SUN, SPARKLES, TREE, WAVES, FLAME, BOOK }

internal val ReaderTheme.glyph: ThemeGlyph?
    get() = when (this) {
        ReaderTheme.SEASONS -> ThemeGlyph.CALENDAR
        ReaderTheme.AUTUMN -> ThemeGlyph.LEAF
        ReaderTheme.WINTER -> ThemeGlyph.SNOWFLAKE
        ReaderTheme.SPRING -> ThemeGlyph.BLOSSOM
        ReaderTheme.SUMMER -> ThemeGlyph.SUN
        ReaderTheme.STARLIGHT -> ThemeGlyph.SPARKLES
        ReaderTheme.FOREST -> ThemeGlyph.TREE
        ReaderTheme.OCEAN -> ThemeGlyph.WAVES
        ReaderTheme.HEARTH -> ThemeGlyph.FLAME
        ReaderTheme.LEATHER -> ThemeGlyph.BOOK
        else -> null
    }

@Composable
internal fun ThemeGlyphIcon(glyph: ThemeGlyph, color: Color, size: Dp = 10.dp) {
    Canvas(Modifier.size(size)) { drawGlyph(glyph, color) }
}

/** The lock iOS's PremiumBadge shows (lock.fill). */
@Composable
internal fun LockGlyph(color: Color, size: Dp = 11.dp) {
    Canvas(Modifier.size(size)) {
        val w = this.size.width
        val h = this.size.height
        val stroke = w * 0.16f
        val shackle = Path().apply {
            moveTo(w * 0.3f, h * 0.48f)
            lineTo(w * 0.3f, h * 0.32f)
            cubicTo(w * 0.3f, h * 0.04f, w * 0.7f, h * 0.04f, w * 0.7f, h * 0.32f)
            lineTo(w * 0.7f, h * 0.48f)
        }
        drawPath(shackle, color, style = Stroke(stroke, cap = StrokeCap.Round))
        drawRoundRect(color, Offset(w * 0.14f, h * 0.44f), Size(w * 0.72f, h * 0.52f), CornerRadius(w * 0.12f))
    }
}

private fun DrawScope.drawGlyph(glyph: ThemeGlyph, color: Color) {
    val w = size.width
    val h = size.height
    val c = Offset(w / 2, h / 2)
    val stroke = Stroke(w * 0.12f, cap = StrokeCap.Round, join = StrokeJoin.Round)
    fun line(x1: Float, y1: Float, x2: Float, y2: Float, width: Float = w * 0.12f) =
        drawLine(color, Offset(x1, y1), Offset(x2, y2), width, StrokeCap.Round)
    when (glyph) {
        ThemeGlyph.CALENDAR -> {
            drawRoundRect(color, Offset(w * 0.08f, h * 0.16f), Size(w * 0.84f, h * 0.76f), CornerRadius(w * 0.14f), style = stroke)
            drawRect(color, Offset(w * 0.08f, h * 0.16f), Size(w * 0.84f, h * 0.22f))
            line(w * 0.3f, h * 0.06f, w * 0.3f, h * 0.24f)
            line(w * 0.7f, h * 0.06f, w * 0.7f, h * 0.24f)
        }
        ThemeGlyph.LEAF -> {
            val leaf = Path().apply {
                moveTo(w * 0.12f, h * 0.88f)
                cubicTo(w * 0.05f, h * 0.35f, w * 0.45f, h * 0.08f, w * 0.92f, h * 0.08f)
                cubicTo(w * 0.92f, h * 0.55f, w * 0.65f, h * 0.95f, w * 0.12f, h * 0.88f)
                close()
            }
            drawPath(leaf, color)
        }
        ThemeGlyph.SNOWFLAKE -> for (i in 0 until 3) {
            val a = PI / 2 + i * PI / 3
            val dx = (cos(a) * w * 0.44f).toFloat()
            val dy = (sin(a) * h * 0.44f).toFloat()
            line(c.x - dx, c.y - dy, c.x + dx, c.y + dy, w * 0.1f)
        }
        ThemeGlyph.BLOSSOM -> {
            for (i in 0 until 5) {
                val a = -PI / 2 + i * 2 * PI / 5
                drawCircle(color, w * 0.17f, Offset(c.x + (cos(a) * w * 0.26f).toFloat(), c.y + (sin(a) * h * 0.26f).toFloat()))
            }
            drawCircle(color, w * 0.14f, c)
        }
        ThemeGlyph.SUN -> {
            drawCircle(color, w * 0.2f, c)
            for (i in 0 until 8) {
                val a = i * PI / 4
                line(
                    c.x + (cos(a) * w * 0.32f).toFloat(), c.y + (sin(a) * h * 0.32f).toFloat(),
                    c.x + (cos(a) * w * 0.46f).toFloat(), c.y + (sin(a) * h * 0.46f).toFloat(), w * 0.1f,
                )
            }
        }
        ThemeGlyph.SPARKLES -> {
            fun star(x: Float, y: Float, r: Float) = drawPath(
                Path().apply {
                    moveTo(x, y - r)
                    quadraticTo(x, y, x + r, y)
                    quadraticTo(x, y, x, y + r)
                    quadraticTo(x, y, x - r, y)
                    quadraticTo(x, y, x, y - r)
                    close()
                },
                color,
            )
            star(w * 0.42f, h * 0.58f, w * 0.4f)
            star(w * 0.8f, h * 0.2f, w * 0.2f)
        }
        ThemeGlyph.TREE -> {
            drawPath(
                Path().apply {
                    moveTo(w * 0.5f, h * 0.04f)
                    lineTo(w * 0.9f, h * 0.72f)
                    lineTo(w * 0.1f, h * 0.72f)
                    close()
                },
                color,
            )
            drawRect(color, Offset(w * 0.42f, h * 0.7f), Size(w * 0.16f, h * 0.26f))
        }
        ThemeGlyph.WAVES -> for (row in 0 until 2) {
            val y = h * (0.38f + row * 0.32f)
            val wave = Path().apply {
                moveTo(w * 0.04f, y)
                cubicTo(w * 0.2f, y - h * 0.18f, w * 0.3f, y - h * 0.18f, w * 0.5f, y)
                cubicTo(w * 0.7f, y + h * 0.18f, w * 0.8f, y + h * 0.18f, w * 0.96f, y)
            }
            drawPath(wave, color, style = Stroke(w * 0.12f, cap = StrokeCap.Round))
        }
        ThemeGlyph.FLAME -> drawPath(
            Path().apply {
                moveTo(w * 0.5f, h * 0.02f)
                cubicTo(w * 0.62f, h * 0.3f, w * 0.88f, h * 0.42f, w * 0.86f, h * 0.66f)
                cubicTo(w * 0.84f, h * 0.88f, w * 0.68f, h * 0.98f, w * 0.5f, h * 0.98f)
                cubicTo(w * 0.32f, h * 0.98f, w * 0.14f, h * 0.88f, w * 0.14f, h * 0.66f)
                cubicTo(w * 0.14f, h * 0.48f, w * 0.3f, h * 0.4f, w * 0.34f, h * 0.24f)
                cubicTo(w * 0.42f, h * 0.34f, w * 0.44f, h * 0.42f, w * 0.44f, h * 0.48f)
                cubicTo(w * 0.52f, h * 0.36f, w * 0.54f, h * 0.2f, w * 0.5f, h * 0.02f)
                close()
            },
            color,
        )
        ThemeGlyph.BOOK -> {
            drawRoundRect(color, Offset(w * 0.14f, h * 0.06f), Size(w * 0.72f, h * 0.88f), CornerRadius(w * 0.1f))
            drawRect(Color.White.copy(alpha = 0.55f), Offset(w * 0.26f, h * 0.06f), Size(w * 0.06f, h * 0.88f))
        }
    }
}
