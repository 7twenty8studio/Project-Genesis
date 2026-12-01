package com.genesis.app.explore

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.genesis.app.R
import com.genesis.app.premium.Paywall
import com.genesis.app.settings.Entitlements
import com.genesis.core.bible.StudyRepository
import com.genesis.core.design.LocalReaderColors
import com.genesis.core.domain.bible.ChapterId
import com.genesis.core.domain.bible.PassageReference
import com.genesis.core.domain.bible.BibleBooks
import com.genesis.core.domain.bible.VerseId
import com.genesis.core.domain.study.PersonSummary
import com.genesis.core.domain.study.PlaceSummary
import com.genesis.core.domain.study.TimelineEvent
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * Who, where and what happens in the chapter being read, beside the text
 * (ChapterContextView on iOS, "Bible + Timeline"). Premium's historical
 * content; events, people and places open Explore's pages inside the panel.
 */
@Composable
fun ChapterContextPanel(
    chapter: ChapterId,
    study: StudyRepository?,
    bibleLanguage: String,
    abbreviation: String,
    verses: suspend (Collection<VerseId>) -> Map<VerseId, com.genesis.core.bible.Verse>,
    onRead: (VerseId) -> Unit,
    bottomPadding: Dp,
    modifier: Modifier = Modifier,
) {
    val colors = LocalReaderColors.current
    var stack by rememberSaveable { mutableStateOf(listOf<String>()) }
    val context = ExploreContext(study, bibleLanguage, abbreviation, verses, onRead) { stack = stack + it.key }
    BackHandler(enabled = stack.isNotEmpty()) { stack = stack.dropLast(1) }

    if (!Entitlements.isPremium) {
        Column(modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text(stringResource(R.string.context_locked), style = MaterialTheme.typography.bodyLarge, color = colors.secondaryText)
            Button(onClick = { Paywall.open() }, colors = ButtonDefaults.buttonColors(containerColor = colors.accent, contentColor = colors.background)) {
                Text(stringResource(R.string.unlock_with_premium))
            }
        }
        return
    }

    val top = stack.lastOrNull()?.let(ExploreRoute::of)
    if (top != null && study != null) {
        Column(modifier.background(colors.background)) {
            TextButton(onClick = { stack = stack.dropLast(1) }, modifier = Modifier.padding(start = 4.dp, top = 4.dp)) {
                Text("‹ " + stringResource(R.string.back), color = colors.accent)
            }
            Box(Modifier.weight(1f)) {
                when (top) {
                    is ExploreRoute.Event -> EventPage(top.id, context)
                    is ExploreRoute.PersonPage -> PersonPage(top.id, context)
                    is ExploreRoute.PlacePage -> PlacePage(top.id, context)
                }
            }
        }
        return
    }

    class Found(val events: List<TimelineEvent>, val people: List<PersonSummary>, val places: List<PlaceSummary>)
    val found by produceState<Found?>(null, study, chapter) {
        value = study?.let { repository ->
            withContext(Dispatchers.IO) {
                runCatching {
                    Found(repository.eventsInChapter(chapter), repository.peopleInChapter(chapter, limit = 24), repository.placesInChapter(chapter, limit = 24))
                }.getOrNull()
            }
        }
    }
    Column(
        modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, top = 16.dp, bottom = bottomPadding),
        verticalArrangement = Arrangement.spacedBy(22.dp),
    ) {
        Text(
            PassageReference(BibleBooks.withNumber(chapter.book), chapter.chapter).description(bibleLanguage),
            style = MaterialTheme.typography.titleLarge.copy(fontFamily = FontFamily.Serif, fontWeight = FontWeight.SemiBold),
            color = colors.text,
            modifier = Modifier.semantics { heading() },
        )
        val shown = found ?: return@Column
        if (shown.events.isEmpty() && shown.people.isEmpty() && shown.places.isEmpty()) {
            Text(stringResource(R.string.context_empty), style = MaterialTheme.typography.bodyLarge, color = colors.secondaryText)
        }
        if (shown.events.isNotEmpty()) {
            Section(stringResource(R.string.events)) {
                shown.events.forEach { event ->
                    EventRow(event, bibleLanguage, Modifier.fillMaxWidth().clickable { context.open(ExploreRoute.Event(event.id)) }.padding(vertical = 6.dp))
                }
            }
        }
        if (shown.places.isNotEmpty()) {
            Section(stringResource(R.string.places)) { Chips(shown.places.map { it.name }) { context.open(ExploreRoute.PlacePage(shown.places[it].id)) } }
        }
        if (shown.people.isNotEmpty()) {
            Section(stringResource(R.string.people)) { Chips(shown.people.map { it.name }) { context.open(ExploreRoute.PersonPage(shown.people[it].id)) } }
        }
    }
}
