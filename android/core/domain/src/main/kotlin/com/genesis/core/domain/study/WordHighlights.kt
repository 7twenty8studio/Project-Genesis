package com.genesis.core.domain.study

import com.genesis.core.domain.bible.VerseId

// Highlights on part of a verse (VRS-20), as WordHighlights.swift: a few
// words in their own colour, drawn over the verse's own highlight. Stored as
// word positions (the verse, the Bible it was made in, the first and last
// word), never the words; shown only in that Bible. Counted the same way as
// on iPhone (supabase/functions/_shared/fixtures/word_highlights.json).

/** A run of words in one verse, by position: both ends included, from 0. */
data class WordRange(val first: Int, val last: Int) {
    init {
        require(first <= last) { "first after last" }
    }

    fun contains(word: Int): Boolean = word in first..last
    fun overlaps(other: WordRange): Boolean = first <= other.last && other.first <= last

    companion object {
        /** From an anchor word to another, in either direction. */
        fun between(a: Int, b: Int) = WordRange(minOf(a, b), maxOf(a, b))
    }
}

/**
 * Where a verse's words are: runs of characters between white space.
 * Punctuation stays with its word ("beginning," is one word).
 */
object VerseWords {
    /** Each word as [start, end) offsets (UTF-16, as Kotlin strings count) in [text]. */
    fun ranges(text: String): List<IntRange> {
        val result = mutableListOf<IntRange>()
        var start = -1
        for (index in text.indices) {
            if (isSpace(text[index])) {
                if (start >= 0) {
                    result += start until index
                    start = -1
                }
            } else if (start < 0) {
                start = index
            }
        }
        if (start >= 0) result += start until text.length
        return result
    }

    fun words(text: String): List<String> = ranges(text).map { text.substring(it.first, it.last + 1) }

    /** The exact words of a range as the verse has them (a line break reads as a space). Null if the verse is shorter. */
    fun text(range: WordRange, text: String): String? {
        val words = ranges(text)
        if (range.first < 0 || range.last >= words.size) return null
        return text.substring(words[range.first].first, words[range.last].last + 1).replace('\n', ' ')
    }

    /** Unicode White_Space, the same set iOS uses (`VerseWords.isSpace`). Every one is a single UTF-16 unit. */
    fun isSpace(char: Char): Boolean = when (char.code) {
        in 0x09..0x0D, 0x20, 0x85, 0xA0, 0x1680, in 0x2000..0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000 -> true
        else -> false
    }
}

/** A word highlight's place and colour. */
data class WordMark(val range: WordRange, val color: HighlightColor)

/**
 * Painting a colour (or the eraser, null) over some words: what's under the
 * new range is replaced, marks either side are trimmed or split, and
 * touching marks of one colour join up (`WordMarks` on iOS).
 */
object WordMarks {
    fun applying(color: HighlightColor?, range: WordRange, existing: List<WordMark>): List<WordMark> {
        val result = mutableListOf<WordMark>()
        for (mark in existing) {
            if (!mark.range.overlaps(range)) {
                result += mark
                continue
            }
            if (mark.range.first < range.first) result += WordMark(WordRange(mark.range.first, range.first - 1), mark.color)
            if (mark.range.last > range.last) result += WordMark(WordRange(range.last + 1, mark.range.last), mark.color)
        }
        if (color != null) result += WordMark(range, color)
        return joined(result)
    }

    fun joined(marks: List<WordMark>): List<WordMark> {
        val result = mutableListOf<WordMark>()
        for (mark in marks.sortedBy { it.range.first }) {
            val last = result.lastOrNull()
            if (last != null && last.color == mark.color && last.range.last + 1 >= mark.range.first) {
                result[result.size - 1] = WordMark(WordRange(last.range.first, maxOf(last.range.last, mark.range.last)), last.color)
            } else {
                result += mark
            }
        }
        return result
    }
}

/** One word of a chapter: its verse and its place in the verse. */
data class WordPoint(val verse: VerseId, val word: Int) : Comparable<WordPoint> {
    override fun compareTo(other: WordPoint): Int =
        compareValuesBy(this, other, { it.verse.rawValue }, { it.word })
}

/**
 * Words being selected in the reader: from the word first pressed
 * ([anchor]) to the one under the finger ([focus]), either way, across verses.
 */
data class WordSelection(val anchor: WordPoint, val focus: WordPoint) {
    constructor(word: WordPoint) : this(word, word)

    val start: WordPoint get() = minOf(anchor, focus)
    val end: WordPoint get() = maxOf(anchor, focus)

    fun contains(point: WordPoint): Boolean = point >= start && point <= end

    /** One word range per verse, for saving: [verses] in order with their word counts. A verse inside is taken whole. */
    fun perVerse(verses: List<Pair<VerseId, Int>>): List<Pair<VerseId, WordRange>> = verses.mapNotNull { (verse, words) ->
        if (verse < start.verse || verse > end.verse || words <= 0) return@mapNotNull null
        val first = (if (verse == start.verse) start.word else 0).coerceIn(0, words - 1)
        val last = (if (verse == end.verse) end.word else words - 1).coerceIn(0, words - 1)
        if (first > last) null else verse to WordRange(first, last)
    }

    /** The selected words exactly as the verses have them (copying, sharing). */
    fun text(verses: List<Pair<VerseId, String>>): String {
        val byId = verses.toMap()
        return perVerse(verses.map { it.first to VerseWords.ranges(it.second).size })
            .mapNotNull { (verse, range) -> byId[verse]?.let { VerseWords.text(range, it) } }
            .joinToString(" ")
    }
}

object WordHighlights {
    /** Word highlights sync as public.word_highlights (migration 20261130000000, ran 30 November 2026). iOS: `WordHighlight.syncs`. */
    const val SYNCS = true
}
