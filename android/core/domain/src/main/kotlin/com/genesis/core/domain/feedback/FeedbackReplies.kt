package com.genesis.core.domain.feedback

/**
 * One reply from the Versely team to something the person sent from
 * Settings › Send Feedback (VRS-25), as FeedbackReply on iOS. Read through
 * public.my_feedback_replies(). Times are epoch milliseconds.
 */
data class FeedbackReply(
    val id: String,
    val feedbackId: String,
    val repliedAt: Long,
    val reply: String,
    val category: String?,
    /** What the person wrote. */
    val feedback: String,
    val sentAt: Long,
)

/** A message the person sent and the replies to it, oldest reply first. */
data class FeedbackThread(
    val feedbackId: String,
    val category: String,
    val message: String,
    val sentAt: Long,
    val replies: List<FeedbackReply>,
) {
    val lastReplyAt: Long get() = replies.lastOrNull()?.repliedAt ?: sentAt
}

/** The rules, as FeedbackReplyRules on iOS: threads, what's new, when to ask. */
object FeedbackReplyRules {
    /** How long a check lasts: replies are rare. */
    const val CHECK_INTERVAL_MS: Long = 6 * 60 * 60 * 1000L

    val CATEGORIES = setOf("bug", "idea", "question", "scripture", "other")

    /** One thread per message, the most recently answered first. */
    fun threads(replies: List<FeedbackReply>): List<FeedbackThread> =
        replies.groupBy { it.feedbackId }
            .map { (id, group) ->
                val sorted = group.sortedBy { it.repliedAt }
                val first = sorted.first()
                FeedbackThread(
                    feedbackId = id,
                    category = first.category?.takeIf { it in CATEGORIES } ?: "other",
                    message = first.feedback,
                    sentAt = first.sentAt,
                    replies = sorted,
                )
            }
            .sortedByDescending { it.lastReplyAt }

    /** Replies the person hasn't opened yet. */
    fun unseen(replies: List<FeedbackReply>, seen: Set<String>): Int = replies.count { it.id !in seen }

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
