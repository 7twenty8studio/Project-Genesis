package com.genesis.app.reader.backdrop

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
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

internal fun DrawScope.drawLeather(book: LeatherBound.Book, image: ImageBitmap) {
    drawRect(Color(0xFF000000 or LeatherBound.LEATHER_HEX.toLong()))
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
