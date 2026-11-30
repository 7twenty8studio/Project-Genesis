package com.genesis.app.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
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
import com.genesis.core.domain.feedback.FeedbackReply
import com.genesis.core.domain.feedback.FeedbackThread
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

/**
 * Settings › Replies to Your Feedback (and Home's card), as
 * FeedbackRepliesView.swift: what the person sent, and the Versely team's
 * answers (VRS-25).
 */
@Composable
fun FeedbackRepliesScreen(onDone: () -> Unit, modifier: Modifier = Modifier) {
    val colors = LocalReaderColors.current
    val app = LocalContext.current.applicationContext as VerselyApplication
    val store = app.feedbackReplies
    val replies by store.replies.collectAsStateWithLifecycle()
    val seen by store.seen.collectAsStateWithLifecycle()
    // Replies that were new when the screen opened keep their mark while it's open.
    val newOnOpen = remember { replies.map { it.id }.toSet() - seen }
    val threads = remember(replies) { store.threads(replies) }
    LaunchedEffect(Unit) {
        store.markAllSeen()
        store.refresh(force = true)
        store.markAllSeen()
    }

    Column(modifier.fillMaxSize().background(colors.background).statusBarsPadding()) {
        Row(Modifier.fillMaxWidth().padding(start = 8.dp, end = 8.dp, top = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            TextButton(onClick = onDone) { Text("‹ " + stringResource(R.string.settings), color = colors.accent) }
            Text(
                stringResource(R.string.feedback_replies),
                style = MaterialTheme.typography.titleMedium,
                color = colors.text,
                textAlign = TextAlign.Center,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f).semantics { heading() },
            )
            Spacer(Modifier.size(96.dp, 1.dp))
        }
        Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(20.dp)) {
            if (threads.isEmpty()) {
                Column(Modifier.fillMaxWidth().padding(vertical = 48.dp, horizontal = 16.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("✉", style = MaterialTheme.typography.headlineMedium, color = colors.secondaryText)
                    Text(stringResource(R.string.feedback_replies_empty_title), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold, color = colors.text)
                    Text(stringResource(R.string.feedback_replies_empty_message), color = colors.secondaryText, textAlign = TextAlign.Center)
                }
            }
            for (thread in threads) ThreadCard(thread, newOnOpen)
        }
    }
}

@Composable
private fun ThreadCard(thread: FeedbackThread, newOnOpen: Set<String>) {
    val colors = LocalReaderColors.current
    Group {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(stringResource(R.string.feedback_you_wrote, date(thread.sentAt, FormatStyle.MEDIUM, withTime = false)), style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold, color = colors.secondaryText)
            Text(thread.message, style = MaterialTheme.typography.bodyMedium, color = colors.secondaryText, maxLines = 6, overflow = TextOverflow.Ellipsis)
        }
        for (reply in thread.replies) {
            HorizontalDivider(Modifier.padding(start = 16.dp), color = colors.separator)
            ReplyRow(reply, isNew = reply.id in newOnOpen)
        }
    }
}

@Composable
private fun ReplyRow(reply: FeedbackReply, isNew: Boolean) {
    val colors = LocalReaderColors.current
    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(stringResource(R.string.feedback_versely_team), style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold, color = colors.accent)
            if (isNew) {
                Text(
                    stringResource(R.string.feedback_reply_new),
                    style = MaterialTheme.typography.labelSmall,
                    fontWeight = FontWeight.Bold,
                    color = colors.accent,
                    modifier = Modifier.background(colors.accent.copy(alpha = 0.15f), RoundedCornerShape(50)).padding(horizontal = 6.dp, vertical = 2.dp),
                )
            }
            Spacer(Modifier.weight(1f))
            Text(date(reply.repliedAt, FormatStyle.MEDIUM, withTime = true), style = MaterialTheme.typography.labelSmall, color = colors.secondaryText)
        }
        SelectionContainer { Text(reply.reply, style = MaterialTheme.typography.bodyLarge, color = colors.text) }
    }
}

/** Home: "The Versely team replied", while a reply is unread (FeedbackReplyCard on iOS). */
@Composable
fun FeedbackReplyCard(onOpen: () -> Unit) {
    val colors = LocalReaderColors.current
    val app = LocalContext.current.applicationContext as VerselyApplication
    val replies by app.feedbackReplies.replies.collectAsStateWithLifecycle()
    val seen by app.feedbackReplies.seen.collectAsStateWithLifecycle()
    val unseen = app.feedbackReplies.unseen(replies, seen)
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

private fun date(millis: Long, style: FormatStyle, withTime: Boolean): String {
    val formatter = if (withTime) DateTimeFormatter.ofLocalizedDateTime(style, FormatStyle.SHORT) else DateTimeFormatter.ofLocalizedDate(style)
    return formatter.format(Instant.ofEpochMilli(millis).atZone(ZoneId.systemDefault()))
}
