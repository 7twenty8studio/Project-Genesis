package com.genesis.app.reader

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.text.style.TextOverflow
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.genesis.app.premium.Paywall
import com.genesis.app.settings.Entitlements
import com.genesis.core.bible.Topic
import com.genesis.core.bible.TopicEntry
import com.genesis.core.bible.TopicPassage
import com.genesis.core.bible.TopicSummary
import com.genesis.core.domain.bible.BibleBooks
import com.genesis.core.domain.bible.PassageReference
import com.genesis.core.domain.search.SearchOrder
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.genesis.app.R
import com.genesis.core.bible.Verse
import com.genesis.core.design.LocalReaderColors
import com.genesis.core.design.ReaderColors
import com.genesis.core.domain.bible.ChapterId
import com.genesis.core.domain.bible.ReferenceParser
import com.genesis.core.domain.bible.VerseId
import com.genesis.core.domain.search.SearchHighlighter

/**
 * Instant search over the Bible being read, as SearchContent on iOS: a typed
 * reference ("Go to John 3:16"), book names, then verses with the matching
 * words marked. Verses are shown verbatim; a tap opens the reader there.
 * Premium's advanced search adds the testament and order filters and opens
 * topics from Nave's index (free accounts see the topics, locked).
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun SearchSheet(
    search: SearchUiState,
    scripture: TextStyle,
    viewModel: ReaderViewModel,
    onOpen: (VerseId) -> Unit,
    onDismiss: () -> Unit,
) {
    val colors = LocalReaderColors.current
    val focus = remember { FocusRequester() }
    LaunchedEffect(Unit) { focus.requestFocus() }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = colors.background,
    ) {
        SearchContent(search, scripture, viewModel, onOpen, Modifier.fillMaxWidth().fillMaxHeight(0.94f).imePadding(), focus = focus) {
            TextButton(onClick = onDismiss) {
                Text(stringResource(R.string.done), color = colors.accent, fontWeight = FontWeight.SemiBold)
            }
        }
    }
}

/** The search field and results: in the sheet on a phone, or the study panel beside the text. */
@Composable
internal fun SearchContent(
    search: SearchUiState,
    scripture: TextStyle,
    viewModel: ReaderViewModel,
    onOpen: (VerseId) -> Unit,
    modifier: Modifier = Modifier,
    focus: FocusRequester? = null,
    trailing: @Composable () -> Unit = {},
) {
    val colors = LocalReaderColors.current
    val onText: (String) -> Unit = viewModel::search
    // A topic opened from the results, shown in place of them (Back returns).
    var shownTopic by rememberSaveable { mutableStateOf<Int?>(null) }
    shownTopic?.let { id ->
        BackHandler { shownTopic = null }
        TopicDetail(id, scripture, viewModel, onOpen, onBack = { shownTopic = null }, onTopic = { shownTopic = it }, modifier = modifier)
        return
    }
    Column(modifier) {
        Row(Modifier.padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
            OutlinedTextField(
                value = search.text,
                onValueChange = onText,
                placeholder = { Text(stringResource(R.string.search)) },
                singleLine = true,
                keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.None, autoCorrectEnabled = false, imeAction = ImeAction.Search),
                colors = OutlinedTextFieldDefaults.colors(
                    focusedTextColor = colors.text,
                    unfocusedTextColor = colors.text,
                    focusedBorderColor = colors.accent,
                    unfocusedBorderColor = colors.separator,
                    cursorColor = colors.accent,
                ),
                modifier = Modifier.weight(1f).then(if (focus != null) Modifier.focusRequester(focus) else Modifier),
            )
            trailing()
        }
        LazyColumn(Modifier.fillMaxWidth(), contentPadding = androidx.compose.foundation.layout.PaddingValues(bottom = 24.dp)) {
            val results = search.results
            if (search.text.isBlank()) {
                item { SectionTitle(stringResource(R.string.search_try)) }
                items(examples) { example ->
                    val text = stringResource(example)
                    Row_(text, colors) { onText(text) }
                }
                return@LazyColumn
            }
            item { SearchFilters(search, viewModel) }
            results.reference?.let { reference ->
                item {
                    Text(
                        stringResource(R.string.go_to, reference.description(search.language)),
                        style = MaterialTheme.typography.titleMedium,
                        color = colors.accent,
                        modifier = Modifier.fillMaxWidth().clickable { onOpen(reference.firstVerse) }.padding(horizontal = 20.dp, vertical = 14.dp),
                    )
                }
            }
            if (results.bookSuggestions.isNotEmpty()) {
                item { SectionTitle(stringResource(R.string.books)) }
                items(results.bookSuggestions) { book ->
                    Row_(book.name(search.language), colors) { onOpen(ChapterId(book.id, 1).firstVerse) }
                }
            }
            if (search.topics.isNotEmpty()) {
                item { SectionTitle(stringResource(R.string.topics)) }
                items(search.topics, key = { "topic-${it.id}" }) { topic ->
                    TopicRow(topic, colors) {
                        // Topic search is part of Premium's advanced search.
                        if (Entitlements.isPremium) shownTopic = topic.id else Paywall.open()
                    }
                }
            }
            if (results.verses.isNotEmpty()) {
                item {
                    val total = results.totalMatches
                    val shown = results.verses.size
                    SectionTitle(
                        if (shown < total) stringResource(R.string.verses_showing, total, shown)
                        else if (total == 1) stringResource(R.string.one_verse) else stringResource(R.string.verse_count, total),
                    )
                }
                items(results.verses, key = { it.id.rawValue }) { verse ->
                    VerseResult(verse, results.terms, search.language, scripture, colors) { onOpen(verse.id) }
                }
            } else if (results.text.isNotEmpty() && results.isEmpty) {
                item {
                    Text(
                        stringResource(R.string.no_verses_found, search.translationAbbreviation),
                        style = MaterialTheme.typography.bodyMedium,
                        color = colors.secondaryText,
                        modifier = Modifier.padding(20.dp),
                    )
                }
            }
        }
    }
}

/** Premium's filters (testament and order), or a locked row that opens the paywall. */
@Composable
private fun SearchFilters(search: SearchUiState, viewModel: ReaderViewModel) {
    val colors = LocalReaderColors.current
    if (!Entitlements.isPremium) {
        Row(
            Modifier.fillMaxWidth().clickable { Paywall.open() }.padding(horizontal = 20.dp, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Text(stringResource(R.string.search_filters_locked), style = MaterialTheme.typography.bodyMedium, color = colors.secondaryText, modifier = Modifier.weight(1f))
            PremiumTag()
        }
        HorizontalDivider(Modifier.padding(start = 20.dp), color = colors.separator)
        return
    }
    Column(Modifier.padding(horizontal = 16.dp, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Segmented(
            options = SearchScopeOption.entries.map {
                stringResource(
                    when (it) {
                        SearchScopeOption.ALL -> R.string.search_scope_all
                        SearchScopeOption.OLD -> R.string.old_testament
                        SearchScopeOption.NEW -> R.string.new_testament
                    },
                )
            },
            selected = search.scope.ordinal,
            onSelect = { viewModel.setSearchFilters(SearchScopeOption.entries[it], search.order) },
        )
        Segmented(
            options = listOf(stringResource(R.string.search_order_relevance), stringResource(R.string.search_order_canonical)),
            selected = search.order.ordinal,
            onSelect = { viewModel.setSearchFilters(search.scope, SearchOrder.entries[it]) },
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun Segmented(options: List<String>, selected: Int, onSelect: (Int) -> Unit) {
    val colors = LocalReaderColors.current
    SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
        options.forEachIndexed { index, title ->
            SegmentedButton(
                selected = index == selected,
                onClick = { onSelect(index) },
                shape = SegmentedButtonDefaults.itemShape(index, options.size),
                colors = SegmentedButtonDefaults.colors(
                    activeContainerColor = colors.accent.copy(alpha = 0.16f),
                    activeContentColor = colors.text,
                    inactiveContainerColor = colors.background,
                    inactiveContentColor = colors.secondaryText,
                    activeBorderColor = colors.separator,
                    inactiveBorderColor = colors.separator,
                ),
                icon = {},
            ) { com.genesis.app.FittedText(title, style = MaterialTheme.typography.labelLarge) }
        }
    }
}

@Composable
private fun TopicRow(topic: TopicSummary, colors: ReaderColors, onClick: () -> Unit) {
    Column {
        Row(
            Modifier.fillMaxWidth().clickable(onClick = onClick).padding(horizontal = 20.dp, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Text(topic.name, style = MaterialTheme.typography.bodyLarge, color = colors.text, modifier = Modifier.weight(1f))
            Text(passageCount(topic.referenceCount), style = MaterialTheme.typography.bodyMedium, color = colors.secondaryText)
            if (!Entitlements.isPremium) PremiumTag()
        }
        HorizontalDivider(Modifier.padding(start = 20.dp), color = colors.separator)
    }
}

@Composable
private fun passageCount(count: Int): String =
    if (count == 1) stringResource(R.string.one_passage) else stringResource(R.string.passage_count, count)

/**
 * One topic: its headings and the passages under each, with the first verse
 * from the Bible being read, verbatim (TopicDetailView on iOS). A tap opens
 * the reader there.
 */
@Composable
private fun TopicDetail(
    id: Int,
    scripture: TextStyle,
    viewModel: ReaderViewModel,
    onOpen: (VerseId) -> Unit,
    onBack: () -> Unit,
    onTopic: (Int) -> Unit,
    modifier: Modifier,
) {
    val colors = LocalReaderColors.current
    val topic by produceState<Topic?>(null, id) { value = viewModel.topic(id) }
    val shown = topic
    val verses by produceState(emptyMap<VerseId, Verse>(), shown) {
        val starts = shown?.entries?.flatMap { entry -> entry.passages.take(PASSAGES_SHOWN).map { it.start } }.orEmpty()
        value = if (starts.isEmpty()) emptyMap() else viewModel.verses(starts)
    }
    val search by viewModel.search.collectAsStateWithLifecycle()
    Column(modifier) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            TextButton(onClick = onBack) { Text(stringResource(R.string.back), color = colors.accent) }
            Text(
                shown?.summary?.name ?: stringResource(R.string.topic),
                style = MaterialTheme.typography.titleMedium,
                color = colors.text,
                modifier = Modifier.weight(1f).semantics { heading() },
                maxLines = 1,
            )
        }
        if (shown == null) return@Column
        LazyColumn(Modifier.fillMaxWidth(), contentPadding = androidx.compose.foundation.layout.PaddingValues(bottom = 24.dp)) {
            val top = shown.entries.filter { it.parentId == null }
            for (entry in top) {
                item(key = "e${entry.id}") { SectionTitle(entry.label) }
                passageItems(entry, verses, search.language, scripture, colors, onOpen)
                for (child in shown.entries.filter { it.parentId == entry.id }) {
                    item(key = "c${child.id}") {
                        Text(child.label, style = MaterialTheme.typography.titleSmall, color = colors.text, modifier = Modifier.padding(start = 20.dp, end = 20.dp, top = 10.dp))
                    }
                    passageItems(child, verses, search.language, scripture, colors, onOpen)
                }
            }
            if (shown.seeAlso.isNotEmpty()) {
                item { SectionTitle(stringResource(R.string.see_also)) }
                items(shown.seeAlso, key = { "s${it.id}" }) { other -> Row_(other.name, colors) { onTopic(other.id) } }
            }
            item {
                Column(Modifier.padding(20.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(
                        stringResource(R.string.topic_verses_from, search.translationAbbreviation, stringResource(R.string.topic_attribution)),
                        style = MaterialTheme.typography.bodySmall,
                        color = colors.secondaryText,
                    )
                    if (shown.isTranslated) {
                        Text(stringResource(R.string.topic_translated_note), style = MaterialTheme.typography.bodySmall, color = colors.secondaryText)
                    }
                }
            }
        }
    }
}

private const val PASSAGES_SHOWN = 30

/** "Numbers 17" for a whole chapter, else "John 3:16–18" (TopicPassage.reference on iOS). */
private fun topicReference(passage: TopicPassage, language: String): String {
    val start = passage.start
    val book = BibleBooks.withNumber(start.book)
    val reference = if (passage.isWholeChapter) PassageReference(book, start.chapter)
    else PassageReference(book, start.chapter, start.verse, passage.end.verse.takeIf { it != start.verse })
    return reference.description(language)
}

private fun LazyListScope.passageItems(
    entry: TopicEntry,
    verses: Map<VerseId, Verse>,
    language: String,
    scripture: TextStyle,
    colors: ReaderColors,
    onOpen: (VerseId) -> Unit,
) {
    items(entry.passages.take(PASSAGES_SHOWN), key = { "p${entry.id}-${it.start.rawValue}-${it.end.rawValue}" }) { passage ->
        Column(Modifier.fillMaxWidth().clickable { onOpen(passage.start) }.padding(horizontal = 20.dp, vertical = 10.dp)) {
            Text(topicReference(passage, language), style = MaterialTheme.typography.labelLarge, color = colors.accent)
            verses[passage.start]?.let { verse ->
                Text(
                    verse.displayText,
                    style = scripture.copy(fontSize = 16.sp, lineHeight = 22.sp),
                    color = colors.text,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.padding(top = 2.dp),
                )
            }
        }
    }
    if (entry.passages.size > PASSAGES_SHOWN) {
        item(key = "m${entry.id}") {
            Text(
                pluralMore(entry.passages.size - PASSAGES_SHOWN),
                style = MaterialTheme.typography.bodySmall,
                color = colors.secondaryText,
                modifier = Modifier.padding(horizontal = 20.dp, vertical = 6.dp),
            )
        }
    }
}

@Composable
private fun pluralMore(count: Int): String = stringResource(R.string.and_more, count)

private val examples = listOf(
    R.string.search_example_john,
    R.string.search_example_psalm,
    R.string.search_example_forgiveness,
    R.string.search_example_love,
    R.string.search_example_shepherd,
    R.string.search_example_romans,
)

@Composable
private fun SectionTitle(text: String) {
    Text(
        text,
        style = MaterialTheme.typography.labelLarge,
        color = LocalReaderColors.current.secondaryText,
        modifier = Modifier.padding(start = 20.dp, end = 20.dp, top = 16.dp, bottom = 6.dp).semantics { heading() },
    )
}

@Composable
private fun Row_(text: String, colors: ReaderColors, onClick: () -> Unit) {
    Column {
        Text(
            text,
            style = MaterialTheme.typography.bodyLarge,
            color = colors.text,
            modifier = Modifier.fillMaxWidth().clickable(onClick = onClick).padding(horizontal = 20.dp, vertical = 12.dp),
        )
        HorizontalDivider(Modifier.padding(start = 20.dp), color = colors.separator)
    }
}

@Composable
private fun VerseResult(verse: Verse, terms: List<String>, language: String, scripture: TextStyle, colors: ReaderColors, onClick: () -> Unit) {
    Column(Modifier.fillMaxWidth().clickable(onClick = onClick).padding(horizontal = 20.dp, vertical = 12.dp)) {
        Text(
            ReferenceParser.describe(verse.id.rawValue, language = language),
            style = MaterialTheme.typography.labelLarge,
            color = colors.accent,
        )
        Text(
            marked(verse.displayText, terms, colors),
            style = scripture.copy(fontSize = 17.sp, lineHeight = 24.sp),
            color = colors.text,
            modifier = Modifier.padding(top = 4.dp),
        )
    }
    HorizontalDivider(Modifier.padding(start = 20.dp), color = colors.separator)
}

/** The verse verbatim, its matching words in semibold on a light tint. */
private fun marked(text: String, terms: List<String>, colors: ReaderColors): AnnotatedString = buildAnnotatedString {
    append(text)
    for (range in SearchHighlighter.matchRanges(text, terms)) {
        addStyle(SpanStyle(fontWeight = FontWeight.SemiBold, background = colors.accent.copy(alpha = 0.16f)), range.first, range.last + 1)
    }
}
