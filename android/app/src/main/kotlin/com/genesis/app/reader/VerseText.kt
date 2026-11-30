package com.genesis.app.reader

import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.awaitLongPressOrCancellation
import androidx.compose.foundation.gestures.drag
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.changedToUp
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.dp
import com.genesis.core.domain.bible.VerseId
import com.genesis.core.domain.study.WordPoint
import com.genesis.core.domain.study.WordSelection

/**
 * Choosing words in the reader (VRS-20), as ReaderTextView on iOS: the
 * words chosen now (drawn over the text, never built into it, so the pages
 * don't re-measure as the finger moves) and where each change goes.
 * Provided around the reader's own text only.
 */
internal class WordChoosing(
    val selection: WordSelection?,
    val tint: Color,
    val onWords: (WordSelection, finished: Boolean) -> Unit,
)

internal val LocalWordChoosing = compositionLocalOf<WordChoosing?> { null }

/** One word in a text: its place in its verse and its characters, [start, end). */
private data class WordSlot(val point: WordPoint, val start: Int, val end: Int)

/**
 * Scripture text that knows which verse a tap lands on (the verse id each
 * verse carries as an annotation), as ReaderTap on iOS: a tap on a verse
 * selects it; a tap on a note's mark opens it. A long press selects the
 * word under the finger and dragging on (or either handle afterwards)
 * takes in more words, across verses ([LocalWordChoosing]).
 */
@Composable
internal fun VerseText(
    text: AnnotatedString,
    style: TextStyle,
    color: Color,
    onVerseTap: (VerseId) -> Unit,
    modifier: Modifier = Modifier,
    onNoteTap: (String) -> Unit = {},
    /** Every other tap, with the verse under it (if any) and its x here; the reader decides (ReaderTap). */
    onTap: ((VerseId?, Float) -> Unit)? = null,
) {
    var layout by remember { mutableStateOf<TextLayoutResult?>(null) }
    val choosing by rememberUpdatedState(LocalWordChoosing.current)
    val haptics = LocalHapticFeedback.current
    val slots = remember(text) {
        text.getStringAnnotations(WORD_TAG, 0, text.length).mapNotNull { annotation ->
            val parts = annotation.item.split(':')
            val verse = parts.getOrNull(0)?.toIntOrNull() ?: return@mapNotNull null
            val word = parts.getOrNull(1)?.toIntOrNull() ?: return@mapNotNull null
            WordSlot(WordPoint(VerseId(verse), word), annotation.start, annotation.end)
        }.sortedBy { it.start }
    }

    fun offsetAt(position: Offset): Int? {
        val result = layout ?: return null
        val line = result.getLineForVerticalPosition(position.y)
        if (position.x < result.getLineLeft(line) - 8 || position.x > result.getLineRight(line) + 8) return null
        return result.getOffsetForPosition(position)
    }
    fun verseAt(position: Offset): VerseId? {
        val offset = offsetAt(position) ?: return null
        return text.getStringAnnotations(VERSE_TAG, offset, offset + 1).firstOrNull()?.item?.toIntOrNull()?.let(::VerseId)
    }
    /** A note's mark is small, so a tap just beside it counts too. */
    fun noteAt(position: Offset): String? {
        val offset = offsetAt(position) ?: return null
        return text.getStringAnnotations(NOTE_TAG, (offset - 1).coerceAtLeast(0), offset + 1).firstOrNull()?.item
    }
    /**
     * The word at a point: the one under it (or the nearer one on a space)
     * with [nearestOnly], else (dragging) the last word starting at or
     * before it, so past a line's end or over a verse number still finds one.
     */
    fun wordAt(position: Offset, nearestOnly: Boolean = false): WordPoint? {
        if (slots.isEmpty()) return null
        val offset = (if (nearestOnly) offsetAt(position) else layout?.getOffsetForPosition(position)) ?: return null
        var found = slots.first()
        for (slot in slots) if (slot.start <= offset) found = slot else break
        if (nearestOnly && offset !in found.start until found.end) {
            val next = slots.firstOrNull { it.start > offset }
            if (next != null && next.start - offset < offset - found.end + 1) found = next
        }
        return found.point
    }
    /** This text's characters for the chosen words, and whether each end of the selection is here. */
    fun chosen(selection: WordSelection): Triple<IntRange, Boolean, Boolean>? {
        val inside = slots.filter { selection.contains(it.point) }
        val first = inside.firstOrNull() ?: return null
        val last = inside.last()
        return Triple(first.start until last.end, first.point == selection.start, last.point == selection.end)
    }
    /** Where the handles' knobs are, in this text's coordinates. */
    fun knobs(selection: WordSelection): Pair<Offset?, Offset?> {
        val result = layout ?: return null to null
        val (range, startsHere, endsHere) = chosen(selection) ?: return null to null
        val start = result.getCursorRect(range.first)
        val end = endCaret(result, range)
        return (if (startsHere) Offset(start.left, start.top - KNOB_LIFT) else null) to
            (if (endsHere) Offset(end.left, end.bottom + KNOB_LIFT) else null)
    }

    Text(
        text,
        style = style,
        color = color,
        inlineContent = remember(text, style) { IlluminatedInitial.content(text, style) },
        onTextLayout = { layout = it },
        modifier = modifier
            .drawBehind {
                val words = choosing ?: return@drawBehind
                val selection = words.selection ?: return@drawBehind
                val result = layout ?: return@drawBehind
                val (range, startsHere, endsHere) = chosen(selection) ?: return@drawBehind
                if (range.last + 1 > text.length) return@drawBehind
                drawPath(result.getPathForRange(range.first, range.last + 1), words.tint.copy(alpha = 0.28f))
                val radius = 5.dp.toPx()
                val stroke = 2.dp.toPx()
                if (startsHere) {
                    val rect = result.getCursorRect(range.first)
                    drawLine(words.tint, Offset(rect.left, rect.top), Offset(rect.left, rect.bottom), strokeWidth = stroke)
                    drawCircle(words.tint, radius, Offset(rect.left, rect.top - KNOB_LIFT))
                }
                if (endsHere) {
                    val rect = endCaret(result, range)
                    drawLine(words.tint, Offset(rect.left, rect.top), Offset(rect.left, rect.bottom), strokeWidth = stroke)
                    drawCircle(words.tint, radius, Offset(rect.left, rect.bottom + KNOB_LIFT))
                }
            }
            .pointerInput(text) {
                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = false)
                    val words = choosing
                    val selection = words?.selection
                    // A drag that starts on a handle moves that end; the other stays put.
                    if (words != null && selection != null) {
                        val (startKnob, endKnob) = knobs(selection)
                        val reach = 28.dp.toPx()
                        val onStart = startKnob != null && (down.position - startKnob).getDistance() <= reach
                        val onEnd = !onStart && endKnob != null && (down.position - endKnob).getDistance() <= reach
                        if (onStart || onEnd) {
                            down.consume()
                            val fixed = if (onStart) selection.end else selection.start
                            var current = selection
                            drag(down.id) { change ->
                                change.consume()
                                val word = wordAt(change.position) ?: return@drag
                                val next = WordSelection(fixed, word)
                                if (next != current) {
                                    current = next
                                    haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                    words.onWords(next, false)
                                }
                            }
                            words.onWords(current, true)
                            return@awaitEachGesture
                        }
                    }
                    val held = awaitLongPressOrCancellation(down.id)
                    if (held == null) {
                        // Lifted before the long press: a tap (a scroll or swipe took the finger otherwise).
                        val up = currentEvent.changes.firstOrNull { it.id == down.id }
                        if (up != null && up.changedToUp()) {
                            up.consume()
                            val note = noteAt(up.position)
                            when {
                                note != null -> onNoteTap(note)
                                onTap != null -> onTap(verseAt(up.position), up.position.x)
                                else -> verseAt(up.position)?.let(onVerseTap)
                            }
                        }
                        return@awaitEachGesture
                    }
                    held.consume()
                    val word = if (words != null) wordAt(held.position, nearestOnly = true) else null
                    if (words == null || word == null) {
                        // No words to choose here: the long press selects the verse, as before.
                        verseAt(held.position)?.let(onVerseTap)
                        drag(down.id) { it.consume() }
                        return@awaitEachGesture
                    }
                    var current = WordSelection(word)
                    haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                    words.onWords(current, false)
                    drag(down.id) { change ->
                        change.consume()
                        val next = wordAt(change.position)?.let { WordSelection(current.anchor, it) } ?: return@drag
                        if (next != current) {
                            current = next
                            haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                            words.onWords(next, false)
                        }
                    }
                    words.onWords(current, true)
                }
            },
    )
}

/**
 * The end handle's line: just after the last chosen character, on that
 * character's own line. (The caret after it can sit at the start of the
 * next line when the words end a line or a paragraph.)
 */
private fun endCaret(result: TextLayoutResult, range: IntRange): androidx.compose.ui.geometry.Rect {
    val box = result.getBoundingBox(range.last)
    val line = result.getLineForOffset(range.last)
    return androidx.compose.ui.geometry.Rect(box.right, result.getLineTop(line), box.right, result.getLineBottom(line))
}

/** On each word of a verse: "<verse id>:<word index>" (ChapterAnnotated's appendVerses). */
internal const val WORD_TAG = "word"

private const val KNOB_LIFT = 4f

