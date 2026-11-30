package com.genesis.app.settings

import android.content.Context
import com.genesis.app.account.AccountService
import com.genesis.core.domain.feedback.FeedbackReply
import com.genesis.core.domain.feedback.FeedbackReplyRules
import com.genesis.core.domain.feedback.FeedbackThread
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.put
import java.time.OffsetDateTime
import java.util.UUID

/**
 * Replies to the person's feedback (VRS-25), as FeedbackReplies on iOS:
 * kept on the device (so they show offline), checked when Versely comes back
 * (at most every six hours, or at once on the replies screen) and marked
 * seen when opened. Signed-out senders are found by a random reply key this
 * device sends with each message; nobody else can look it up. Android has
 * no push yet, so replies show on Home and in Settings.
 */
class FeedbackReplies(context: Context, private val account: AccountService) {
    private val prefs = context.getSharedPreferences("feedbackReplies", Context.MODE_PRIVATE)
    private val json = Json { ignoreUnknownKeys = true }
    private val lock = Mutex()

    private val _replies = MutableStateFlow(decode(prefs.getString(KEY_CACHE, null)))
    val replies: StateFlow<List<FeedbackReply>> = _replies.asStateFlow()

    private val _seen = MutableStateFlow(prefs.getStringSet(KEY_SEEN, emptySet()).orEmpty().toSet())
    val seen: StateFlow<Set<String>> = _seen.asStateFlow()

    private val _hasSentFeedback = MutableStateFlow(prefs.getString(KEY_REPLY_KEY, null) != null)
    /** Feedback was sent from this device (it has a reply key). */
    val hasSentFeedback: StateFlow<Boolean> = _hasSentFeedback.asStateFlow()

    fun threads(replies: List<FeedbackReply>): List<FeedbackThread> = FeedbackReplyRules.threads(replies)
    fun unseen(replies: List<FeedbackReply>, seen: Set<String>): Int = FeedbackReplyRules.unseen(replies, seen)

    /** This device's reply key, made the first time feedback is sent. */
    fun replyKey(): String {
        prefs.getString(KEY_REPLY_KEY, null)?.let { return it }
        val key = UUID.randomUUID().toString().lowercase()
        prefs.edit().putString(KEY_REPLY_KEY, key).apply()
        _hasSentFeedback.value = true
        return key
    }

    /** Asks the server for replies (FeedbackReplyRules.shouldCheck). Quiet on failure. */
    suspend fun refresh(force: Boolean = false) {
        val client = account.client ?: return
        val signedIn = account.state.value.user != null
        val last = prefs.getLong(KEY_CHECKED, 0L).takeIf { it > 0 }
        if (!FeedbackReplyRules.shouldCheck(_hasSentFeedback.value, signedIn, last, System.currentTimeMillis(), force)) return
        if (!lock.tryLock()) return
        try {
            val token = if (signedIn) runCatching { account.accessToken() }.getOrNull() else null
            val key = prefs.getString(KEY_REPLY_KEY, null)
            val params = buildJsonObject { put("p_reply_key", key?.let(::JsonPrimitive) ?: JsonNull) }.toString()
            val body = withContext(Dispatchers.IO) { client.rpc("my_feedback_replies", params, token) }
            val fresh = parse(body)
            _replies.value = fresh
            prefs.edit().putString(KEY_CACHE, encode(fresh)).putLong(KEY_CHECKED, System.currentTimeMillis()).apply()
            // Forget ids that are gone (a deleted account's, another account's).
            val ids = fresh.map { it.id }.toSet()
            saveSeen(_seen.value intersect ids)
        } catch (_: Exception) {
            // Tried again next time.
        } finally {
            lock.unlock()
        }
    }

    /** Everything shown has been read. */
    fun markAllSeen() {
        val all = _replies.value.map { it.id }.toSet()
        if (all.all { it in _seen.value }) return
        saveSeen(_seen.value + all)
    }

    private fun saveSeen(ids: Set<String>) {
        _seen.value = ids
        prefs.edit().putStringSet(KEY_SEEN, ids).apply()
    }

    private fun parse(body: String): List<FeedbackReply> =
        json.parseToJsonElement(body.ifBlank { "[]" }).jsonArray.mapNotNull { element ->
            val row = element as? JsonObject ?: return@mapNotNull null
            fun text(key: String) = (row[key] as? JsonPrimitive)?.takeIf { it !is JsonNull }?.contentOrNull
            FeedbackReply(
                id = text("reply_id")?.lowercase() ?: return@mapNotNull null,
                feedbackId = text("feedback_id")?.lowercase() ?: return@mapNotNull null,
                repliedAt = text("replied_at")?.let(::millis) ?: return@mapNotNull null,
                reply = text("reply") ?: return@mapNotNull null,
                category = text("category"),
                feedback = text("feedback").orEmpty(),
                sentAt = text("sent_at")?.let(::millis) ?: return@mapNotNull null,
            )
        }

    private fun millis(stamp: String): Long? =
        runCatching { OffsetDateTime.parse(stamp.replace(' ', 'T')).toInstant().toEpochMilli() }.getOrNull()

    private fun encode(replies: List<FeedbackReply>): String = buildJsonArray {
        for (reply in replies) add(buildJsonObject {
            put("reply_id", reply.id)
            put("feedback_id", reply.feedbackId)
            put("replied_at", java.time.Instant.ofEpochMilli(reply.repliedAt).toString())
            put("reply", reply.reply)
            reply.category?.let { put("category", it) }
            put("feedback", reply.feedback)
            put("sent_at", java.time.Instant.ofEpochMilli(reply.sentAt).toString())
        })
    }.toString()

    private fun decode(cached: String?): List<FeedbackReply> =
        cached?.let { runCatching { parse(it) }.getOrNull() }.orEmpty()

    private companion object {
        const val KEY_REPLY_KEY = "replyKey"
        const val KEY_SEEN = "seen"
        const val KEY_CACHE = "replies"
        const val KEY_CHECKED = "checked"
    }
}
