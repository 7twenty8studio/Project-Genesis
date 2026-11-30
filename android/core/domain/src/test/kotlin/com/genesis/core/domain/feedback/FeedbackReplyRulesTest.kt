package com.genesis.core.domain.feedback

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** The same cases as FeedbackRepliesTests.swift. */
class FeedbackReplyRulesTest {
    private val base = 1_800_000_000_000L

    private fun message(hours: Long, fromSender: Boolean = false, id: String = java.util.UUID.randomUUID().toString()) =
        FeedbackMessage(id, base + hours * 3_600_000L, "Thanks!", fromSender)

    private fun ticket(id: String, status: FeedbackTicketStatus = FeedbackTicketStatus.OPEN, category: String? = "bug", messages: List<FeedbackMessage> = emptyList()) =
        FeedbackTicket(id, category, "Can I highlight one word?", base, status, messages)

    @Test
    fun openAndResolvedListsMostRecentActivityFirst() {
        val quiet = ticket("a", messages = listOf(message(1)))
        val busy = ticket("b", FeedbackTicketStatus.WAITING, messages = listOf(message(5)))
        val done = ticket("c", FeedbackTicketStatus.RESOLVED, messages = listOf(message(9)))
        val all = listOf(quiet, done, busy)
        assertEquals(listOf("b", "a"), FeedbackReplyRules.tickets(all, FeedbackTicketFilter.OPEN).map { it.id })
        assertEquals(listOf("c"), FeedbackReplyRules.tickets(all, FeedbackTicketFilter.RESOLVED).map { it.id })
        assertEquals("c", FeedbackReplyRules.sorted(all).first().id)
    }

    @Test
    fun anUnansweredTicketCountsFromWhenItWasSent() {
        val fresh = ticket("a")
        assertEquals(base, fresh.lastActivity)
        assertTrue(fresh.teamReplies.isEmpty())
    }

    @Test
    fun anUnknownCategoryReadsAsSomethingElse() {
        assertEquals("other", ticket("a", category = "praise").kind)
        assertEquals("other", ticket("a", category = null).kind)
        assertEquals("idea", ticket("a", category = "idea").kind)
    }

    @Test
    fun unseenCountsOnlyTheTeamsRepliesNotOpened() {
        val tickets = listOf(
            ticket("a", messages = listOf(message(1, id = "opened"), message(2, fromSender = true), message(3))),
            ticket("b", FeedbackTicketStatus.RESOLVED, messages = listOf(message(4))),
        )
        assertEquals(2, FeedbackReplyRules.unseen(tickets, setOf("opened")))
        assertEquals(1, FeedbackReplyRules.unseen(tickets[0], setOf("opened")))
        assertEquals(0, FeedbackReplyRules.unseen(emptyList(), setOf("opened")))
    }

    @Test
    fun answersAreTrimmedAndKeptWithinTheServersLimit() {
        assertEquals("Through the Bible in a year", FeedbackReplyRules.replyText("  Through the Bible in a year \n"))
        assertNull(FeedbackReplyRules.replyText(" \n "))
        assertNotNull(FeedbackReplyRules.replyText("a".repeat(2000)))
        assertNull(FeedbackReplyRules.replyText("a".repeat(2001)))
    }

    @Test
    fun answeringMovesTheTicketBackToInProgress() {
        val waiting = ticket("a", FeedbackTicketStatus.WAITING, messages = listOf(message(1)))
        val answered = FeedbackReplyRules.replied(waiting, "r", "Plan 2", base + 7_200_000L)
        assertEquals(FeedbackTicketStatus.IN_PROGRESS, answered.status)
        assertEquals("r", answered.messages.last().id)
        assertTrue(answered.messages.last().fromSender)
        assertEquals(base + 7_200_000L, answered.lastActivity)
    }

    @Test
    fun resolvingAndReopening() {
        val resolved = FeedbackReplyRules.resolved(ticket("a", FeedbackTicketStatus.IN_PROGRESS), true)
        assertEquals(FeedbackTicketStatus.RESOLVED, resolved.status)
        assertEquals(FeedbackTicketStatus.OPEN, FeedbackReplyRules.resolved(resolved, false).status)
    }

    @Test
    fun statusesMatchTheServer() {
        assertEquals(listOf("open", "in_progress", "waiting", "resolved"), FeedbackTicketStatus.entries.map { it.raw })
        assertEquals(FeedbackTicketStatus.IN_PROGRESS, FeedbackTicketStatus.of("in_progress"))
        assertEquals(FeedbackTicketStatus.OPEN, FeedbackTicketStatus.of("archived"))
    }

    @Test
    fun theServersSentencesBecomeTheAppsOwn() {
        assertEquals(FeedbackProblem.TOO_MANY, FeedbackReplyRules.problem("Too many replies today. Try again tomorrow."))
        assertEquals(FeedbackProblem.INVALID_REPLY, FeedbackReplyRules.problem("Write between 1 and 2000 characters."))
        assertEquals(FeedbackProblem.FAILED, FeedbackReplyRules.problem("Not your feedback."))
    }

    @Test
    fun asksOnlyWithSomethingToFindAndNotTooOften() {
        val now = base
        assertFalse(FeedbackReplyRules.shouldCheck(hasSentFeedback = false, signedIn = false, lastChecked = null, now = now, force = true))
        assertTrue(FeedbackReplyRules.shouldCheck(hasSentFeedback = true, signedIn = false, lastChecked = null, now = now, force = false))
        assertTrue(FeedbackReplyRules.shouldCheck(hasSentFeedback = false, signedIn = true, lastChecked = null, now = now, force = false))
        val recently = now - 3_600_000L
        assertFalse(FeedbackReplyRules.shouldCheck(hasSentFeedback = true, signedIn = true, lastChecked = recently, now = now, force = false))
        assertTrue(FeedbackReplyRules.shouldCheck(hasSentFeedback = true, signedIn = true, lastChecked = recently, now = now, force = true))
        assertTrue(FeedbackReplyRules.shouldCheck(hasSentFeedback = true, signedIn = false, lastChecked = now - 7 * 3_600_000L, now = now, force = false))
        // A clock moved back doesn't stop the checks.
        assertTrue(FeedbackReplyRules.shouldCheck(hasSentFeedback = true, signedIn = false, lastChecked = now + 3_600_000L, now = now, force = false))
    }
}
