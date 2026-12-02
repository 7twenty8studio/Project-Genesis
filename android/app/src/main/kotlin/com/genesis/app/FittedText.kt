package com.genesis.app

import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.material3.LocalTextStyle
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.isSpecified
import androidx.compose.ui.unit.sp

/**
 * A label that always stays on one line: tab titles, segmented controls and
 * header buttons. With a large system font or display size it shrinks to fit
 * (down to [minFontSize]) rather than breaking a word over two lines, as
 * iOS's labels do; an ellipsis only if it still can't fit.
 */
@Composable
fun FittedText(
    text: String,
    modifier: Modifier = Modifier,
    color: Color = Color.Unspecified,
    style: TextStyle = LocalTextStyle.current,
    textAlign: TextAlign? = null,
    minFontSize: TextUnit = 9.sp,
) {
    val full = style.fontSize.takeIf { it.isSpecified } ?: 14.sp
    Text(
        text,
        modifier = modifier,
        color = color,
        style = style,
        textAlign = textAlign,
        maxLines = 1,
        softWrap = false,
        overflow = TextOverflow.Ellipsis,
        autoSize = TextAutoSize.StepBased(
            minFontSize = minOf(minFontSize.value, full.value).sp,
            maxFontSize = full,
            stepSize = 0.5.sp,
        ),
    )
}

/**
 * One text size for a row of labels that share the width evenly (the tab
 * bar): the largest size, up to [style]'s grown by at most [maxScale] of the
 * system font scale, at which every label fits in [itemWidth]. As iOS keeps
 * its tab bar labels from growing with Dynamic Type, they all stay the same
 * size and none is cut short.
 */
@Composable
fun rememberSharedLabelStyle(
    labels: List<String>,
    itemWidth: androidx.compose.ui.unit.Dp,
    style: TextStyle,
    maxScale: Float = 1.3f,
    minFontSize: TextUnit = 8.sp,
): TextStyle {
    val density = androidx.compose.ui.platform.LocalDensity.current
    val measurer = androidx.compose.ui.text.rememberTextMeasurer()
    return androidx.compose.runtime.remember(labels, itemWidth, style, density) {
        val base = (style.fontSize.takeIf { it.isSpecified } ?: 12.sp).value
        // sp grows with the font scale; hold it to maxScale of the base.
        var size = base * minOf(density.fontScale, maxScale) / density.fontScale
        val available = with(density) { itemWidth.toPx() }
        // The floor is a size on screen: sp grows with the font scale, so a
        // floor of 8sp at 2× would itself be too big to fit anything.
        val floor = minFontSize.value / density.fontScale
        while (size > floor) {
            val sized = style.copy(fontSize = size.sp)
            val widest = labels.maxOfOrNull { measurer.measure(it, sized, maxLines = 1, softWrap = false).size.width } ?: 0
            if (widest <= available) break
            size -= 0.5f
        }
        style.copy(fontSize = maxOf(size, floor).sp)
    }
}

/**
 * Gives [content] one text style for a row of [labels] sharing [modifier]'s
 * width evenly (a segmented control): every label the same size, the largest
 * at which all fit on one line once [itemPadding] is taken from each share.
 */
@Composable
fun SharedLabelRow(
    labels: List<String>,
    style: TextStyle,
    itemPadding: androidx.compose.ui.unit.Dp,
    modifier: Modifier = Modifier,
    maxScale: Float = Float.MAX_VALUE,
    content: @Composable (TextStyle) -> Unit,
) {
    androidx.compose.foundation.layout.BoxWithConstraints(modifier) {
        val shared = rememberSharedLabelStyle(
            labels,
            itemWidth = maxWidth / maxOf(labels.size, 1) - itemPadding,
            style = style,
            maxScale = maxScale,
        )
        content(shared)
    }
}
