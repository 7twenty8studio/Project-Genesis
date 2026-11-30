package com.genesis.app.settings

import android.content.Context
import com.genesis.app.account.AccountService
import com.genesis.core.cloud.SupabaseError
import com.genesis.core.domain.feedback.FeedbackMessage
import com.genesis.core.domain.feedback.FeedbackProblem
import com.genesis.core.domain.feedback.FeedbackReplyRules
import com.genesis.core.domain.feedback.FeedbackTicket
import com.genesis.core.domain.feedback.FeedbackTicketFilter
import com.genesis.core.domain.feedback.FeedbackTicketStatus
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.put
import java.time.Instant
import java.time.OffsetDateTime
import java.util.UUID

/** A change to a ticket that didn't go through. */
class FeedbackTicketException(val problem: FeedbackProblem) : Exception(problem.name)

/**
 * The person's feedback tickets (VRS-25), as FeedbackReplies on iOS: kept on
 * the device (so they show offline), checked when Versely comes back (at
 * most every six hours, or at once on the screen) and marked seen when
 * opened. People answer the team, mark a ticket resolved (or reopen it) and
 * delete it. Signed-out senders are found by a random reply key this device
 * sends with each message; nobody else can look it up. Android has no push
 * yet, so replies show on Home and in Settings.
 */
class FeedbackReplies(context: Context, private val account: AccountService) {
    private val prefs = context.getSharedPreferences("feedbackReplies", Context.MODE_PRIVATE)
    private val json = Json { ignoreUnknownKeys = true }
    private val lock = Mutex()

    private val _tickets = MutableStateFlow(decode(prefs.getString(KEY_CACHE, null)))
    val tickets: StateFlow<List<FeedbackTicket>> = _tickets.asStateFlow()

    private val _seen = MutableStateFlow(prefs.getStringSet(KEY_SEEN, emptySet()).orEmpty().toSet())
    val seen: StateFlow<Set<String>> = _seen.asStateFlow()

    private val _hasSentFeedback = MutableStateFlow(prefs.getString(KEY_REPLY_KEY, null) != null)
    /** Feedback was sent from this device (it has a reply key). */
    val hasSentFeedback: StateFlow<Boolean> = _hasSentFeedback.asStateFlow()

    init {
        // The first version kept replies alone; the tickets replace them at the next check, due at once.
        if (prefs.contains(KEY_OLD_CACHE)) prefs.edit().remove(KEY_OLD_CACHE).remove(KEY_CHECKED).apply()
    }

    fun tickets(tickets: List<FeedbackTicket>, filter: FeedbackTicketFilter) = FeedbackReplyRules.tickets(tickets, filter)
    fun unseen(tickets: List<FeedbackTicket>, seen: Set<String>): Int = FeedbackReplyRules.unseen(tickets, seen)
    fun unseen(ticket: FeedbackTicket, seen: Set<String>): Int = FeedbackReplyRules.unseen(ticket, seen)

    /** This device's reply key, made the first time feedback is sent. */
    fun replyKey(): String {
        prefs.getString(KEY_REPLY_KEY, null)?.let { return it }
        val key = UUID.randomUUID().toString().lowercase()
        prefs.edit().putString(KEY_REPLY_KEY, key).apply()
        _hasSentFeedback.value = true
        return key
    }

    /** Asks the server for the tickets (FeedbackReplyRules.shouldCheck). Quiet on failure. */
    suspend fun refresh(force: Boolean = false) {
        val signedIn = account.state.value.user != null
        val last = prefs.getLong(KEY_CHECKED, 0L).takeIf { it > 0 }
        if (account.client == null) return
        if (!FeedbackReplyRules.shouldCheck(_hasSentFeedback.value, signedIn, last, System.currentTimeMillis(), force)) return
        if (!lock.tryLock()) return
        try {
            val fresh = parse(call("my_feedback_tickets"))
            prefs.edit().putLong(KEY_CHECKED, System.currentTimeMillis()).apply()
            apply(fresh)
        } catch (_: Exception) {
            // Tried again next time.
        } finally {
            lock.unlock()
        }
    }

    /** Sends the person's answer to the team. Throws FeedbackTicketException. */
    suspend fun reply(ticket: FeedbackTicket, draft: String) {
        val text = FeedbackReplyRules.replyText(draft) ?: throw FeedbackTicketException(FeedbackProblem.INVALID_REPLY)
        val body = call("reply_to_my_feedback", "p_feedback_id" to JsonPrimitive(ticket.id), "p_message" to JsonPrimitive(text))
        val id = runCatching { json.parseToJsonElement(body).let { (it as? JsonPrimitive)?.contentOrNull } }.getOrNull() ?: UUID.randomUUID().toString()
        update(FeedbackReplyRules.replied(ticket, id.lowercase(), text, System.currentTimeMillis()))
    }

    /** Marks the ticket resolved, or reopens it. */
    suspend fun setResolved(ticket: FeedbackTicket, resolved: Boolean) {
        call("set_my_feedback_resolved", "p_feedback_id" to JsonPrimitive(ticket.id), "p_resolved" to JsonPrimitive(resolved))
        update(FeedbackReplyRules.resolved(ticket, resolved))
    }

    /** Deletes the message and its whole conversation, here and on the server. */
    suspend fun delete(ticket: FeedbackTicket) {
        call("delete_my_feedback", "p_feedback_id" to JsonPrimitive(ticket.id))
        apply(_tickets.value.filter { it.id != ticket.id })
    }

    /** The ticket's replies have been read. */
    fun markSeen(ticket: FeedbackTicket) {
        val ids = ticket.teamReplies.map { it.id }
        if (ids.all { it in _seen.value }) return
        saveSeen(_seen.value + ids)
    }

    /** Calls one of the feedback functions as the account, with this device's reply key. */
    private suspend fun call(function: String, vararg arguments: Pair<String, JsonElement>): String {
        val client = account.client ?: throw FeedbackTicketException(FeedbackProblem.NOT_CONNECTED)
        val token = if (account.state.value.user != null) runCatching { account.accessToken() }.getOrNull() else null
        val key = prefs.getString(KEY_REPLY_KEY, null)
        val params = buildJsonObject {
            arguments.forEach { (name, value) -> put(name, value) }
            put("p_reply_key", key?.let(::JsonPrimitive) ?: JsonNull)
        }.toString()
        return try {
            withContext(Dispatchers.IO) { client.rpc(function, params, token) }
        } catch (error: SupabaseError.Http) {
            throw FeedbackTicketException(FeedbackReplyRules.problem(error.message))
        } catch (error: SupabaseError) {
            throw FeedbackTicketException(FeedbackProblem.NOT_CONNECTED)
        }
    }

    private fun update(ticket: FeedbackTicket) {
        val others = _tickets.value.filter { it.id != ticket.id }
        apply(others + ticket)
    }

    private fun apply(fresh: List<FeedbackTicket>) {
        val sorted = FeedbackReplyRules.sorted(fresh)
        _tickets.value = sorted
        prefs.edit().putString(KEY_CACHE, encode(sorted)).apply()
        // Forget ids that are gone (a deleted ticket, another account's).
        val ids = sorted.flatMap { ticket -> ticket.messages.map { it.id } }.toSet()
        saveSeen(_seen.value intersect ids)
    }

    private fun saveSeen(ids: Set<String>) {
        _seen.value = ids
        prefs.edit().putStringSet(KEY_SEEN, ids).apply()
    }

    /** my_feedback_tickets() rows (also the cache's shape). */
    private fun parse(body: String): List<FeedbackTicket> =
        json.parseToJsonElement(body.ifBlank { "[]" }).jsonArray.mapNotNull { element ->
            val row = element as? JsonObject ?: return@mapNotNull null
            FeedbackTicket(
                id = row.text("feedback_id")?.lowercase() ?: return@mapNotNull null,
                category = row.text("category"),
                message = row.text("feedback").orEmpty(),
                sentAt = row.text("sent_at")?.let(::millis) ?: return@mapNotNull null,
                status = FeedbackTicketStatus.of(row.text("status")),
                messages = (row["messages"] as? JsonArray).orEmpty().mapNotNull { item ->
                    val message = item as? JsonObject ?: return@mapNotNull null
                    FeedbackMessage(
                        id = message.text("id")?.lowercase() ?: return@mapNotNull null,
                        at = message.text("at")?.let(::millis) ?: return@mapNotNull null,
                        text = message.text("message") ?: return@mapNotNull null,
                        fromSender = (message["fromSender"] as? JsonPrimitive)?.booleanOrNull ?: false,
                    )
                },
            )
        }

    private fun JsonObject.text(key: String) = (this[key] as? JsonPrimitive)?.takeIf { it !is JsonNull }?.contentOrNull

    private fun millis(stamp: String): Long? =
        runCatching { OffsetDateTime.parse(stamp.replace(' ', 'T')).toInstant().toEpochMilli() }.getOrNull()
            ?: runCatching { Instant.parse(stamp).toEpochMilli() }.getOrNull()

    private fun encode(tickets: List<FeedbackTicket>): String = buildJsonArray {
        for (ticket in tickets) add(buildJsonObject {
            put("feedback_id", ticket.id)
            ticket.category?.let { put("category", it) }
            put("feedback", ticket.message)
            put("sent_at", Instant.ofEpochMilli(ticket.sentAt).toString())
            put("status", ticket.status.raw)
            put("messages", buildJsonArray {
                for (message in ticket.messages) add(buildJsonObject {
                    put("id", message.id)
                    put("at", Instant.ofEpochMilli(message.at).toString())
                    put("message", message.text)
                    put("fromSender", message.fromSender)
                })
            })
        })
    }.toString()

    private fun decode(cached: String?): List<FeedbackTicket> =
        cached?.let { runCatching { parse(it) }.getOrNull() }.orEmpty()

    private companion object {
        const val KEY_REPLY_KEY = "replyKey"
        const val KEY_SEEN = "seen"
        const val KEY_CACHE = "tickets"
        const val KEY_OLD_CACHE = "replies"
        const val KEY_CHECKED = "checked"
    }
}
