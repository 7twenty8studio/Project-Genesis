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
