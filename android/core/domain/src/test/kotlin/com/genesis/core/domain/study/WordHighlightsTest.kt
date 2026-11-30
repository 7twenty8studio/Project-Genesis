package com.genesis.core.domain.study

import com.genesis.core.domain.bible.VerseId
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** The cases iOS shares (WordHighlightTests.swift), from supabase/functions/_shared/fixtures/word_highlights.json. */
class WordHighlightsTest {
    private val fixtures: JsonObject = run {
        val text = javaClass.classLoader.getResourceAsStream("word_highlights.json")!!.use { it.readBytes().decodeToString() }
        Json.parseToJsonElement(text).jsonObject
    }

    private fun cases(name: String) = fixtures.getValue(name).jsonArray.map { it.jsonObject }

    private fun marks(value: JsonArray) = value.map { item ->
        val parts = item.jsonArray
        WordMark(WordRange(parts[0].jsonPrimitive.int, parts[1].jsonPrimitive.int), HighlightColor.withId(parts[2].jsonPrimitive.content))
    }

    @Test fun countsWordsAsTheIPhoneDoes() {
        val all = cases("words")
        assertTrue(all.isNotEmpty())
        for (case in all) {
            val text = case.getValue("text").jsonPrimitive.content
            assertEquals(case.getValue("words").jsonArray.map { it.jsonPrimitive.content }, VerseWords.words(text), text)
        }
    }

    @Test fun copiesTheWordsVerbatim() {
        for (case in cases("text")) {
            val text = case.getValue("text").jsonPrimitive.content
            val range = WordRange(case.getValue("first").jsonPrimitive.int, case.getValue("last").jsonPrimitive.int)
            val expected = case.getValue("expect").let { if (it is JsonNull) null else it.jsonPrimitive.content }
            assertEquals(expected, VerseWords.text(range, text), text)
        }
    }

    @Test fun paintsOverExistingMarks() {
        for (case in cases("paint")) {
            val bounds = case.getValue("range").jsonArray.map { it.jsonPrimitive.int }
            val color = case.getValue("color").let { if (it is JsonNull) null else HighlightColor.withId(it.jsonPrimitive.content) }
            val result = WordMarks.applying(color, WordRange(bounds[0], bounds[1]), marks(case.getValue("existing").jsonArray))
            assertEquals(marks(case.getValue("expect").jsonArray), result, case.getValue("name").jsonPrimitive.content)
        }
    }

    @Test fun splitsASelectionIntoVerses() {
        for (case in cases("perVerse")) {
            val start = case.getValue("start").jsonArray.map { it.jsonPrimitive.int }
            val end = case.getValue("end").jsonArray.map { it.jsonPrimitive.int }
            val verses = case.getValue("verses").jsonArray.map { val v = it.jsonArray; VerseId(v[0].jsonPrimitive.int) to v[1].jsonPrimitive.int }
            // Chosen backwards (dragging up) gives the same words.
            val selection = WordSelection(WordPoint(VerseId(end[0]), end[1]), WordPoint(VerseId(start[0]), start[1]))
            val result = selection.perVerse(verses).map { listOf(it.first.rawValue, it.second.first, it.second.last) }
            val expected = case.getValue("expect").jsonArray.map { row -> row.jsonArray.map { it.jsonPrimitive.int } }
            assertEquals(expected, result, case.getValue("name").jsonPrimitive.content)
        }
    }
}
