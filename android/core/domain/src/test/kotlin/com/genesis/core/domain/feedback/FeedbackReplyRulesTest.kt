package com.genesis.core.domain.feedback

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** The same cases as FeedbackRepliesTests.swift. */
class FeedbackReplyRulesTest {
    private val base = 1_800_000_000_000L

    private fun reply(feedback: String, hours: Long, category: String? = "bug", id: String = java.util.UUID.randomUUID().toString()) =
        FeedbackReply(id, feedback, base + hours * 3_600_000L, "Thanks!", category, "Can I highlight one word?", base)

    @Test
    fun repliesGroupByMessageMostRecentlyAnsweredFirst() {
        val threads = FeedbackReplyRules.threads(listOf(reply("a", 1), reply("b", 5), reply("a", 3, "idea")))
        assertEquals(listOf("b", "a"), threads.map { it.feedbackId })
        val older = threads[1]
        assertEquals(older.replies.map { it.repliedAt }.sorted(), older.replies.map { it.repliedAt })
        assertEquals("bug", older.category)
        assertEquals("Can I highlight one word?", older.message)
    }

    @Test
    fun anUnknownCategoryReadsAsSomethingElse() {
        assertEquals("other", FeedbackReplyRules.threads(listOf(reply("a", 1, "praise"))).first().category)
    }

    @Test
    fun unseenCountsOnlyRepliesNotOpened() {
        val replies = listOf(reply("a", 1, id = "opened"), reply("a", 2), reply("b", 3))
        assertEquals(2, FeedbackReplyRules.unseen(replies, setOf("opened")))
        assertEquals(0, FeedbackReplyRules.unseen(emptyList(), setOf("opened")))
    }

    @Test
    fun asksOnlyWithSomethingToFindAndNotTooOften() {
        val now = base
        assertFalse(FeedbackReplyRules.shouldCheck(false, false, null, now, force = true))
        assertTrue(FeedbackReplyRules.shouldCheck(true, false, null, now, force = false))
        assertTrue(FeedbackReplyRules.shouldCheck(false, true, null, now, force = false))
        val recently = now - 3_600_000L
        assertFalse(FeedbackReplyRules.shouldCheck(true, true, recently, now, force = false))
        assertTrue(FeedbackReplyRules.shouldCheck(true, true, recently, now, force = true))
        assertTrue(FeedbackReplyRules.shouldCheck(true, false, now - 7 * 3_600_000L, now, force = false))
        assertTrue(FeedbackReplyRules.shouldCheck(true, false, now + 3_600_000L, now, force = false))
    }
}
