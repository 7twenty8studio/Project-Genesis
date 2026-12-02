package com.genesis.app.settings

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.genesis.app.R
import com.genesis.app.VerselyApplication
import com.genesis.core.design.LocalReaderColors
import com.genesis.core.domain.feedback.FeedbackProblem
import com.genesis.core.domain.feedback.FeedbackReplyRules
import com.genesis.core.domain.feedback.FeedbackTicket
import com.genesis.core.domain.feedback.FeedbackTicketFilter
import com.genesis.core.domain.feedback.FeedbackTicketStatus
import kotlinx.coroutines.launch
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

/**
 * Settings › Your Feedback (and Home's card), as FeedbackRepliesView.swift
 * and FeedbackTicketView.swift: everything the person sent, one ticket each,
 * Open or Resolved, and each ticket's conversation with an answer box, Mark
 * Resolved / Reopen and Delete (VRS-25 tickets).
 */
@Composable
fun FeedbackRepliesScreen(onDone: () -> Unit, modifier: Modifier = Modifier) {
    val app = LocalContext.current.applicationContext as VerselyApplication
    val store = app.feedbackReplies
    val tickets by store.tickets.collectAsStateWithLifecycle()
    val seen by store.seen.collectAsStateWithLifecycle()
    var openId by rememberSaveable { mutableStateOf<String?>(null) }
    // Opened for a new reply on a resolved ticket: start on Resolved, where it is.
    var filter by rememberSaveable {
        val newInOpen = store.tickets(tickets, FeedbackTicketFilter.OPEN).any { store.unseen(it, seen) > 0 }
        val newInResolved = store.tickets(tickets, FeedbackTicketFilter.RESOLVED).any { store.unseen(it, seen) > 0 }
        mutableStateOf(if (!newInOpen && newInResolved) FeedbackTicketFilter.RESOLVED else FeedbackTicketFilter.OPEN)
    }
    LaunchedEffect(Unit) { store.refresh(force = true) }

    val open = openId?.let { id -> tickets.firstOrNull { it.id == id } }
    if (openId != null) {
        BackHandler { openId = null }
        TicketScreen(open, onBack = { openId = null }, modifier = modifier)
        return
    }
    Column(modifier.fillMaxSize().background(LocalReaderColors.current.background).statusBarsPadding()) {
        TopBar(stringResource(R.string.settings), onDone)
        FilterRow(filter, tickets) { filter = it }
        val shown = store.tickets(tickets, filter)
        LazyColumn(Modifier.weight(1f).padding(horizontal = 20.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            if (shown.isEmpty()) item { EmptyState(filter) }
            items(shown, key = { it.id }) { ticket -> TicketRow(ticket, store.unseen(ticket, seen)) { openId = ticket.id } }
            item { Spacer(Modifier.size(24.dp)) }
        }
    }
}

@Composable
private fun TopBar(back: String, onBack: () -> Unit, trailing: @Composable () -> Unit = { Spacer(Modifier.size(96.dp, 1.dp)) }) {
    val colors = LocalReaderColors.current
    Row(Modifier.fillMaxWidth().padding(start = 8.dp, end = 8.dp, top = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        TextButton(onClick = onBack) { Text("‹ $back", color = colors.accent) }
        Text(
            stringResource(R.string.feedback_your_feedback),
            style = MaterialTheme.typography.titleMedium,
            color = colors.text,
            textAlign = TextAlign.Center,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f).semantics { heading() },
        )
        trailing()
    }
}

@Composable
private fun FilterRow(filter: FeedbackTicketFilter, tickets: List<FeedbackTicket>, onFilter: (FeedbackTicketFilter) -> Unit) {
    val colors = LocalReaderColors.current
    val choices = FeedbackTicketFilter.entries
    SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 8.dp)) {
        choices.forEachIndexed { index, item ->
            val count = FeedbackReplyRules.tickets(tickets, item).size
            SegmentedButton(
                selected = filter == item,
                onClick = { onFilter(item) },
                shape = SegmentedButtonDefaults.itemShape(index, choices.size),
                colors = SegmentedButtonDefaults.colors(
                    activeContainerColor = colors.accent.copy(alpha = 0.16f),
                    activeContentColor = colors.text,
                    inactiveContainerColor = colors.background,
                    inactiveContentColor = colors.secondaryText,
                    activeBorderColor = colors.separator,
                    inactiveBorderColor = colors.separator,
                ),
                icon = {},
            ) {
                com.genesis.app.FittedText(stringResource(if (item == FeedbackTicketFilter.OPEN) R.string.feedback_filter_open else R.string.feedback_filter_resolved, count))
            }
        }
    }
}

@Composable
private fun EmptyState(filter: FeedbackTicketFilter) {
    val colors = LocalReaderColors.current
    val open = filter == FeedbackTicketFilter.OPEN
    Column(Modifier.fillMaxWidth().padding(vertical = 48.dp, horizontal = 16.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(if (open) "✉" else "✓", style = MaterialTheme.typography.headlineMedium, color = colors.accent)
        Text(stringResource(if (open) R.string.feedback_nothing_open else R.string.feedback_nothing_resolved), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold, color = colors.text)
        Text(stringResource(if (open) R.string.feedback_nothing_open_message else R.string.feedback_nothing_resolved_message), color = colors.secondaryText, textAlign = TextAlign.Center)
    }
}

@Composable
private fun TicketRow(ticket: FeedbackTicket, unseen: Int, onOpen: () -> Unit) {
    val colors = LocalReaderColors.current
    Column(
        Modifier.fillMaxWidth().background(colors.surface, RoundedCornerShape(16.dp)).clickable(onClick = onOpen).padding(14.dp),
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            StatusChip(ticket.status)
            if (unseen > 0) {
                val label = stringResource(R.string.feedback_new_reply)
                Box(Modifier.size(8.dp).background(colors.accent, CircleShape).semantics { contentDescription = label })
            }
            Spacer(Modifier.weight(1f))
            Text(date(ticket.lastActivity, withTime = false), style = MaterialTheme.typography.labelSmall, color = colors.secondaryText)
        }
        Text(stringResource(categoryTitle(ticket.kind)), style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold, color = colors.secondaryText)
        Text(ticket.message, style = MaterialTheme.typography.bodyMedium, color = colors.text, maxLines = 2, overflow = TextOverflow.Ellipsis)
        if (ticket.messages.isNotEmpty()) {
            Text(stringResource(R.string.feedback_reply_count, ticket.messages.size), style = MaterialTheme.typography.labelSmall, color = colors.secondaryText)
        }
    }
}

@Composable
internal fun StatusChip(status: FeedbackTicketStatus) {
    val colors = LocalReaderColors.current
    val tint = when (status) {
        FeedbackTicketStatus.WAITING -> colors.accent
        FeedbackTicketStatus.RESOLVED -> colors.secondaryText
        else -> colors.text
    }
    Text(
        stringResource(statusTitle(status)),
        style = MaterialTheme.typography.labelSmall,
        fontWeight = FontWeight.SemiBold,
        color = tint,
        modifier = Modifier.background(tint.copy(alpha = 0.14f), RoundedCornerShape(50)).padding(horizontal = 8.dp, vertical = 3.dp),
    )
}

/** One ticket: the conversation, oldest first, with the answer box and the menu. */
@Composable
private fun TicketScreen(ticket: FeedbackTicket?, onBack: () -> Unit, modifier: Modifier = Modifier) {
    val colors = LocalReaderColors.current
    val store = (LocalContext.current.applicationContext as VerselyApplication).feedbackReplies
    val scope = rememberCoroutineScope()
    var menu by remember { mutableStateOf(false) }
    var confirmDelete by remember { mutableStateOf(false) }
    var problem by remember { mutableStateOf<FeedbackProblem?>(null) }
    var working by remember { mutableStateOf(false) }
    if (ticket != null) LaunchedEffect(ticket.id, ticket.messages.size) { store.markSeen(ticket) }

    fun run(change: suspend () -> Unit) {
        working = true
        scope.launch {
            try {
                change()
            } catch (error: FeedbackTicketException) {
                problem = error.problem
            } finally {
                working = false
            }
        }
    }

    Column(modifier.fillMaxSize().background(colors.background).statusBarsPadding().navigationBarsPadding().imePadding()) {
        TopBar(stringResource(R.string.feedback_your_feedback), onBack) {
            Box {
                TextButton(onClick = { menu = true }, enabled = ticket != null && !working) { Text("•••", color = colors.accent) }
                DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                    if (ticket != null) {
                        val resolved = ticket.status.isResolved
                        DropdownMenuItem(
                            text = { Text(stringResource(if (resolved) R.string.feedback_reopen else R.string.feedback_mark_resolved)) },
                            onClick = {
                                menu = false
                                run { store.setResolved(ticket, !resolved) }
                            },
                        )
                        DropdownMenuItem(
                            text = { Text(stringResource(R.string.delete)) },
                            onClick = {
                                menu = false
                                confirmDelete = true
                            },
                        )
                    }
                }
            }
        }
        if (ticket == null) {
            Column(Modifier.fillMaxWidth().padding(48.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(stringResource(R.string.feedback_gone), style = MaterialTheme.typography.titleMedium, color = colors.text)
                Text(stringResource(R.string.feedback_gone_message), color = colors.secondaryText, textAlign = TextAlign.Center)
            }
            return@Column
        }
        Conversation(ticket, Modifier.weight(1f))
        HorizontalDivider(color = colors.separator)
        if (ticket.status.isResolved) {
            Text(
                stringResource(R.string.feedback_resolved_note),
                style = MaterialTheme.typography.bodySmall,
                color = colors.secondaryText,
                textAlign = TextAlign.Center,
                modifier = Modifier.fillMaxWidth().padding(14.dp),
            )
        } else {
            AnswerBox(working) { text, done -> run { store.reply(ticket, text); done() } }
        }
    }

    if (confirmDelete && ticket != null) {
        AlertDialog(
            onDismissRequest = { confirmDelete = false },
            title = { Text(stringResource(R.string.feedback_delete_title)) },
            text = { Text(stringResource(R.string.feedback_delete_message)) },
            confirmButton = {
                TextButton(onClick = {
                    confirmDelete = false
                    run {
                        store.delete(ticket)
                        onBack()
                    }
                }) { Text(stringResource(R.string.delete), color = colors.accent) }
            },
            dismissButton = { TextButton(onClick = { confirmDelete = false }) { Text(stringResource(R.string.cancel)) } },
        )
    }
    problem?.let { shown ->
        AlertDialog(
            onDismissRequest = { problem = null },
            title = { Text(stringResource(R.string.feedback_problem_title)) },
            text = { Text(stringResource(problemText(shown))) },
            confirmButton = { TextButton(onClick = { problem = null }) { Text(stringResource(R.string.ok)) } },
        )
    }
}

@Composable
private fun Conversation(ticket: FeedbackTicket, modifier: Modifier) {
    val colors = LocalReaderColors.current
    val list = rememberLazyListState()
    LaunchedEffect(ticket.messages.size) { list.animateScrollToItem(ticket.messages.size + 1) }
    LazyColumn(modifier.fillMaxWidth().padding(horizontal = 16.dp), state = list, verticalArrangement = Arrangement.spacedBy(14.dp)) {
        item {
            Column(Modifier.padding(top = 8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(stringResource(categoryTitle(ticket.kind)), style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold, color = colors.secondaryText, modifier = Modifier.weight(1f))
                    StatusChip(ticket.status)
                }
                if (ticket.status == FeedbackTicketStatus.WAITING) {
                    Text(
                        stringResource(R.string.feedback_waiting_note),
                        style = MaterialTheme.typography.bodySmall,
                        color = colors.text,
                        modifier = Modifier.fillMaxWidth().background(colors.accent.copy(alpha = 0.12f), RoundedCornerShape(12.dp)).padding(10.dp),
                    )
                }
            }
        }
        item { Bubble(ticket.message, ticket.sentAt, fromSender = true) }
        items(ticket.messages, key = { it.id }) { message -> Bubble(message.text, message.at, message.fromSender) }
    }
}

@Composable
private fun Bubble(text: String, at: Long, fromSender: Boolean) {
    val colors = LocalReaderColors.current
    Row(Modifier.fillMaxWidth(), horizontalArrangement = if (fromSender) Arrangement.End else Arrangement.Start) {
        Column(Modifier.widthIn(max = 320.dp), horizontalAlignment = if (fromSender) Alignment.End else Alignment.Start, verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(
                stringResource(if (fromSender) R.string.feedback_you else R.string.feedback_versely_team),
                style = MaterialTheme.typography.labelMedium,
                fontWeight = FontWeight.SemiBold,
                color = if (fromSender) colors.secondaryText else colors.accent,
            )
            SelectionContainer {
                Text(
                    text,
                    style = MaterialTheme.typography.bodyLarge,
                    color = colors.text,
                    modifier = Modifier.background(if (fromSender) colors.accent.copy(alpha = 0.14f) else colors.surface, RoundedCornerShape(16.dp)).padding(12.dp),
                )
            }
            Text(date(at, withTime = true), style = MaterialTheme.typography.labelSmall, color = colors.secondaryText)
        }
    }
}

@Composable
private fun AnswerBox(working: Boolean, onSend: (String, () -> Unit) -> Unit) {
    val colors = LocalReaderColors.current
    var draft by rememberSaveable { mutableStateOf("") }
    val canSend = !working && FeedbackReplyRules.replyText(draft) != null
    Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp), verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        OutlinedTextField(
            value = draft,
            onValueChange = { draft = it.take(FeedbackReplyRules.MAX_REPLY_LENGTH) },
            placeholder = { Text(stringResource(R.string.feedback_answer_hint)) },
            maxLines = 6,
            shape = RoundedCornerShape(18.dp),
            colors = OutlinedTextFieldDefaults.colors(
                focusedTextColor = colors.text,
                unfocusedTextColor = colors.text,
                focusedBorderColor = colors.accent,
                unfocusedBorderColor = colors.separator,
                cursorColor = colors.accent,
                focusedContainerColor = colors.surface,
                unfocusedContainerColor = colors.surface,
            ),
            modifier = Modifier.weight(1f),
        )
        TextButton(onClick = { onSend(draft) { draft = "" } }, enabled = canSend) {
            Text(stringResource(R.string.send), color = if (canSend) colors.accent else colors.secondaryText, fontWeight = FontWeight.SemiBold)
        }
    }
}

/** Home: "The Versely team replied", while a reply is unread (FeedbackReplyCard on iOS). */
@Composable
fun FeedbackReplyCard(onOpen: () -> Unit) {
    val colors = LocalReaderColors.current
    val app = LocalContext.current.applicationContext as VerselyApplication
    val tickets by app.feedbackReplies.tickets.collectAsStateWithLifecycle()
    val seen by app.feedbackReplies.seen.collectAsStateWithLifecycle()
    val unseen = app.feedbackReplies.unseen(tickets, seen)
    if (unseen == 0) return
    Row(
        Modifier.fillMaxWidth().background(colors.surface, RoundedCornerShape(20.dp)).clickable(onClick = onOpen).padding(18.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Text("✉", style = MaterialTheme.typography.titleLarge, color = colors.accent)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(stringResource(R.string.feedback_team_replied), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold, color = colors.text)
            Text(stringResource(R.string.feedback_reply_card_message), style = MaterialTheme.typography.bodyMedium, color = colors.secondaryText)
        }
        Text(
            unseen.toString(),
            style = MaterialTheme.typography.labelMedium,
            fontWeight = FontWeight.Bold,
            color = colors.background,
            textAlign = TextAlign.Center,
            modifier = Modifier.sizeIn(minWidth = 22.dp, minHeight = 22.dp).background(colors.accent, RoundedCornerShape(50)).padding(horizontal = 6.dp, vertical = 2.dp),
        )
        Text("›", color = colors.secondaryText, style = MaterialTheme.typography.titleLarge)
    }
}

private fun statusTitle(status: FeedbackTicketStatus) = when (status) {
    FeedbackTicketStatus.OPEN -> R.string.feedback_status_received
    FeedbackTicketStatus.IN_PROGRESS -> R.string.feedback_status_in_progress
    FeedbackTicketStatus.WAITING -> R.string.feedback_status_waiting
    FeedbackTicketStatus.RESOLVED -> R.string.feedback_status_resolved
}

private fun categoryTitle(kind: String) = when (kind) {
    "bug" -> R.string.feedback_bug
    "idea" -> R.string.feedback_idea
    "question" -> R.string.feedback_question
    "scripture" -> R.string.feedback_scripture
    else -> R.string.feedback_other
}

private fun problemText(problem: FeedbackProblem) = when (problem) {
    FeedbackProblem.NOT_CONNECTED -> R.string.feedback_problem_offline
    FeedbackProblem.TOO_MANY -> R.string.feedback_problem_too_many
    FeedbackProblem.INVALID_REPLY -> R.string.feedback_problem_length
    FeedbackProblem.FAILED -> R.string.feedback_problem_failed
}

private fun date(millis: Long, withTime: Boolean): String {
    val formatter = if (withTime) DateTimeFormatter.ofLocalizedDateTime(FormatStyle.MEDIUM, FormatStyle.SHORT) else DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM)
    return formatter.format(Instant.ofEpochMilli(millis).atZone(ZoneId.systemDefault()))
}
