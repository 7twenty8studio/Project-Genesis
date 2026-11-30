package com.genesis.core.domain.review

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** The cases iOS shares (ReviewPromptTests.swift), from supabase/functions/_shared/fixtures/review_prompt.json. */
class ReviewPromptRuleTest {
    private val fixture: JsonObject = run {
        val text = javaClass.classLoader.getResourceAsStream("review_prompt.json")!!.use { it.readBytes().decodeToString() }
        Json.parseToJsonElement(text).jsonObject
    }

    private fun JsonObject.textOrNull(key: String) = get(key)?.takeUnless { it is JsonNull }?.jsonPrimitive?.content
    private fun JsonObject.intOrNull(key: String) = get(key)?.takeUnless { it is JsonNull }?.jsonPrimitive?.int

    @Test fun sharedCases() {
        val cases = fixture.getValue("cases").jsonArray.map { it.jsonObject }
        assertTrue(cases.size >= 5)
        for (item in cases) {
            val asks = ReviewPromptRule.shouldAsk(
                version = item.getValue("version").jsonPrimitive.content,
                lastAskedVersion = item.textOrNull("lastAskedVersion"),
                daysInUse = item.getValue("daysInUse").jsonPrimitive.int,
                readingDays = item.getValue("readingDays").jsonPrimitive.int,
                lastAskedDaysAgo = item.intOrNull("lastAskedDaysAgo"),
            )
            assertEquals(item.getValue("ask").jsonPrimitive.boolean, asks, item.getValue("name").jsonPrimitive.content)
        }
    }

    @Test fun sharedNumbers() {
        val rules = fixture.getValue("rules").jsonObject
        assertEquals(ReviewPromptRule.MINIMUM_DAYS_IN_USE, rules.getValue("minimumDaysInUse").jsonPrimitive.int)
        assertEquals(ReviewPromptRule.MINIMUM_READING_DAYS, rules.getValue("minimumReadingDays").jsonPrimitive.int)
        assertEquals(ReviewPromptRule.DAYS_BETWEEN_ASKS, rules.getValue("daysBetweenAsks").jsonPrimitive.int)
    }
}
