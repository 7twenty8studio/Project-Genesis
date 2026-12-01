package com.genesis.app.reader.backdrop

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.res.imageResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import com.genesis.app.R
import com.genesis.core.domain.theme.LeatherBound
import kotlin.math.ceil
import kotlin.math.floor

/**
 * Leather Bound's book behind the reader (Founders only), as the leather
 * scene on iOS: the picture drawn from its slices so the gilt and corners
 * keep their scale on any width. The text lives on the cream page
 * ([leatherPaper]); pages there are the theme's cream.
 */
@Composable
fun LeatherBackdrop(book: LeatherBound.Book, modifier: Modifier = Modifier) {
    val image = ImageBitmap.imageResource(
        if (book.picture.art == LeatherBound.Art.WIDE) R.drawable.theme_scene_leather_wide else R.drawable.theme_scene_leather,
    )
    Canvas(modifier.fillMaxSize().clearAndSetSemantics { }) { drawLeather(book, image) }
}

internal fun DrawScope.drawLeather(book: LeatherBound.Book, image: ImageBitmap, background: Boolean = true) {
    if (background) drawRect(Color(0xFF000000 or LeatherBound.LEATHER_HEX.toLong()))
    val picture = book.picture
    val top = picture.y.dp.toPx()
    val height = picture.height.dp.toPx()
    for (slice in picture.slices) {
        val from = minOf(slice.from, slice.to)
        val to = maxOf(slice.from, slice.to)
        val srcX = floor(from * image.width).toInt().coerceIn(0, image.width - 1)
        val srcWidth = (ceil(to * image.width).toInt() - srcX).coerceIn(1, image.width - srcX)
        val x = slice.x.dp.toPx()
        val width = (slice.xEnd - slice.x).dp.toPx()
        // A hair wider, so neighbouring slices never show a seam.
        val dstOffset = IntOffset(floor(x).toInt(), floor(top).toInt())
        val dstSize = IntSize(ceil(width + 0.5f).toInt(), ceil(height).toInt())
        val draw: DrawScope.() -> Unit = {
            drawImage(image, IntOffset(srcX, 0), IntSize(srcWidth, image.height), dstOffset, dstSize, filterQuality = FilterQuality.Medium)
        }
        if (slice.isMirrored) {
            clipRect(x, 0f, x + width, size.height) {
                scale(-1f, 1f, pivot = Offset(x + width / 2, 0f)) { draw() }
            }
        } else {
            draw()
        }
    }
}

/** Puts the reader's text on Leather Bound's cream page, keeping off the printed rules on a wide area. */
fun Modifier.leatherPaper(book: LeatherBound.Book): Modifier {
    val paper = book.paper
    val room: Dp = book.outerRoom.dp
    return this.padding(
        start = paper.x.dp + room,
        top = paper.y.dp,
        end = (book.area.width - paper.maxX).coerceAtLeast(0.0).dp + room,
        bottom = (book.area.height - paper.maxY).coerceAtLeast(0.0).dp,
    )
}

private val Warm = Color(1f, 0.84f, 0.58f)

/**
 * Leather Bound's Gentle Motion, as LeatherMotionLayer on iOS: a candle-warm
 * light breathing high on the page with a few motes drifting in it, and now
 * and then a glint of light running down the gilt edges. Under the words:
 * the pages are clear over the book's cream page (painted only while one
 * curls). It never takes taps and TalkBack skips it. The still (Gentle Motion off, Remove Animations, Battery Saver, the app
 * in the background) keeps the warm light without motes or glint.
 */
@Composable
fun LeatherMotion(book: LeatherBound.Book, animates: Boolean, modifier: Modifier = Modifier) {
    val running = animates && !rememberReduceMotion() && !rememberPowerSave() && rememberResumed()
    val time by rememberMotionTime(running) { 1.0 / 30 }
    val gilt = ImageBitmap.imageResource(
        if (book.picture.art == LeatherBound.Art.WIDE) R.drawable.theme_scene_leather_wide_gilt else R.drawable.theme_scene_leather_gilt,
    )
    Canvas(modifier.fillMaxSize().clearAndSetSemantics { }) {
        val (cx, cy) = LeatherBound.lightCentre(time)
        val strength = if (running) LeatherBound.warmth(time).toFloat() else 0.92f
        val centre = Offset(size.width * cx.toFloat(), size.height * cy.toFloat())
        val radius = maxOf(size.width, size.height) * 0.62f
        // The warm light: a wide soft pool, added to the page.
        drawRect(
            Brush.radialGradient(
                0f to Warm.copy(alpha = 0.10f * strength), 0.5f to Warm.copy(alpha = 0.04f * strength), 1f to Warm.copy(alpha = 0f),
                center = centre, radius = radius,
            ),
            blendMode = BlendMode.Plus,
        )
        // The far corner a little deeper, as if away from the candle.
        drawRect(
            Brush.radialGradient(
                0f to Color.White.copy(alpha = 0f), (0.55f / 1.6f) to Color.White.copy(alpha = 0f), 1f to Color(0.78f, 0.66f, 0.5f, 0.22f),
                center = centre, radius = radius * 1.6f,
            ),
            blendMode = BlendMode.Multiply,
        )
        if (!running) return@Canvas
        // Motes in the light.
        val area = com.genesis.core.domain.theme.SceneSize(size.width / density.toDouble(), size.height / density.toDouble())
        for (mote in LeatherBound.motes) {
            val state = LeatherBound.mote(mote, time, area)
            if (state.opacity <= 0.01) continue
            drawCircle(
                Color(1f, 0.93f, 0.78f, state.opacity.toFloat()),
                radius = mote.radius.toFloat() * density,
                center = Offset(state.x.toFloat() * density, state.y.toFloat() * density),
                blendMode = BlendMode.Plus,
            )
        }
    }
    // The glint, only on the gilt: the gilt mask drawn by the picture's slices, lit where the band passes.
    val position = if (running) LeatherBound.glint(time) else null
    if (position != null) {
        val glow = LeatherBound.glintStrength(time).toFloat()
        Canvas(
            modifier.fillMaxSize().clearAndSetSemantics { }
                .graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen; blendMode = BlendMode.Plus },
        ) {
            drawLeather(book, gilt, background = false)
            val band = size.height * 0.22f
            val y = -band + (size.height + band * 2) * position.toFloat()
            drawRect(
                Brush.linearGradient(
                    0f to Warm.copy(alpha = 0f), 0.5f to Color(1f, 0.96f, 0.84f, 0.75f * glow), 1f to Warm.copy(alpha = 0f),
                    start = Offset(0f, y - band), end = Offset(size.width * 0.15f, y + band),
                ),
                blendMode = BlendMode.SrcIn,
            )
        }
    }
}
