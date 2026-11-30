package com.genesis.core.domain.feedback

/**
 * Where a piece of feedback stands, the same in the app, Studio OS and
 * Versely Ops (app_feedback.status), as FeedbackTicketStatus on iOS.
 */
enum class FeedbackTicketStatus(val raw: String) {
    OPEN("open"),
    IN_PROGRESS("in_progress"),
    WAITING("waiting"),
    RESOLVED("resolved");

    val isResolved: Boolean get() = this == RESOLVED

    companion object {
        fun of(raw: String?): FeedbackTicketStatus = entries.firstOrNull { it.raw == raw } ?: OPEN
    }
}

/** One message after the person's first: the team's replies and the person's answers. Times are epoch milliseconds. */
data class FeedbackMessage(
    val id: String,
    val at: Long,
    val text: String,
    /** Written by the person in the app (otherwise the Versely team). */
    val fromSender: Boolean,
)

/**
 * Something the person sent from Settings › Send Feedback and the
 * conversation about it (VRS-25 tickets), as FeedbackTicket on iOS. Read
 * through public.my_feedback_tickets().
 */
data class FeedbackTicket(
    val id: String,
    val category: String?,
    /** What the person wrote first. */
    val message: String,
    val sentAt: Long,
    val status: FeedbackTicketStatus,
    val messages: List<FeedbackMessage>,
) {
    /** The category, or "other" for one this version doesn't know. */
    val kind: String get() = category?.takeIf { it in FeedbackReplyRules.CATEGORIES } ?: "other"
    val lastActivity: Long get() = messages.lastOrNull()?.at ?: sentAt
    val teamReplies: List<FeedbackMessage> get() = messages.filter { !it.fromSender }
}

/** The two lists people choose between. */
enum class FeedbackTicketFilter { OPEN, RESOLVED }

/** The rules, as FeedbackReplyRules on iOS: lists, what's new, answers, when to ask. */
object FeedbackReplyRules {
    /** How long a check lasts: replies are rare. */
    const val CHECK_INTERVAL_MS: Long = 6 * 60 * 60 * 1000L

    /** The longest answer the server takes (reply_to_my_feedback). */
    const val MAX_REPLY_LENGTH = 2000

    val CATEGORIES = setOf("bug", "idea", "question", "scripture", "other")

    /** Most recent activity first. */
    fun sorted(tickets: List<FeedbackTicket>): List<FeedbackTicket> = tickets.sortedByDescending { it.lastActivity }

    fun tickets(tickets: List<FeedbackTicket>, filter: FeedbackTicketFilter): List<FeedbackTicket> =
        sorted(tickets).filter { it.status.isResolved == (filter == FeedbackTicketFilter.RESOLVED) }

    /** Team replies the person hasn't opened yet (their own answers never count). */
    fun unseen(tickets: List<FeedbackTicket>, seen: Set<String>): Int = tickets.sumOf { unseen(it, seen) }

    fun unseen(ticket: FeedbackTicket, seen: Set<String>): Int = ticket.teamReplies.count { it.id !in seen }

    /** The answer as it's sent: trimmed, and null when empty or too long. */
    fun replyText(draft: String): String? {
        val text = draft.trim()
        return text.takeIf { it.isNotEmpty() && it.codePointCount(0, it.length) <= MAX_REPLY_LENGTH }
    }

    /** The ticket once the person's answer is saved: the server moves it to In Progress at the same moment. */
    fun replied(ticket: FeedbackTicket, id: String, text: String, at: Long): FeedbackTicket =
        ticket.copy(messages = ticket.messages + FeedbackMessage(id, at, text, fromSender = true), status = FeedbackTicketStatus.IN_PROGRESS)

    /** The person marks it resolved, or reopens it. */
    fun resolved(ticket: FeedbackTicket, resolved: Boolean): FeedbackTicket =
        ticket.copy(status = if (resolved) FeedbackTicketStatus.RESOLVED else FeedbackTicketStatus.OPEN)

    /** Why a change didn't go through, from the database's own sentence. */
    fun problem(serverMessage: String?): FeedbackProblem = when {
        serverMessage == null -> FeedbackProblem.FAILED
        "Too many replies" in serverMessage -> FeedbackProblem.TOO_MANY
        "Write between" in serverMessage -> FeedbackProblem.INVALID_REPLY
        else -> FeedbackProblem.FAILED
    }

    /**
     * Ask the server only when there's something to find: feedback sent from
     * this device, or an account (which may have sent from another one).
     */
    fun shouldCheck(hasSentFeedback: Boolean, signedIn: Boolean, lastChecked: Long?, now: Long, force: Boolean): Boolean {
        if (!hasSentFeedback && !signedIn) return false
        if (force || lastChecked == null) return true
        return now - lastChecked >= CHECK_INTERVAL_MS || now < lastChecked
    }
}

/** Why a change to a ticket didn't go through (FeedbackTicketError on iOS). */
enum class FeedbackProblem { NOT_CONNECTED, TOO_MANY, INVALID_REPLY, FAILED }
