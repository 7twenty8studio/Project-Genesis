package com.genesis.app.reader

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.genesis.app.R
import com.genesis.app.audio.HeadphonesIcon
import com.genesis.app.audio.PauseIcon
import com.genesis.app.bibles.languageName
import com.genesis.core.bible.InstalledBible
import com.genesis.core.design.LocalReaderColors

/**
 * The reader's floating controls, as ReaderControls.swift: on the left
 * "‹ John 15 ›" (the name opens the book picker), on the right the Bible,
 * bookmark, listening, reading settings and, on a wide screen, the study
 * panel. A narrow phone moves the bookmark into a More menu rather than
 * squeezing the chapter's name.
 */
@Composable
internal fun ReaderControls(
    state: ReaderUiState,
    listening: ReaderListening?,
    showsListen: Boolean,
    showsOriginalItem: Boolean,
    showsPanelToggle: Boolean,
    onChapterPicker: () -> Unit,
    onPrevious: () -> Unit,
    onNext: () -> Unit,
    onSettings: () -> Unit,
    onBookmark: () -> Unit,
    onChooseBible: (InstalledBible) -> Unit,
    onMoreBibles: () -> Unit,
    onToggleOriginal: () -> Unit,
    onTogglePanel: () -> Unit,
    onReadInParallel: (InstalledBible?) -> Unit = {},
) {
    val colors = LocalReaderColors.current
    val language = state.chapter?.translation?.language ?: "en"
    BoxWithConstraints(Modifier.fillMaxWidth().statusBarsPadding().padding(horizontal = 12.dp, vertical = 4.dp)) {
        // Everything shows while it fits. When it doesn't (a small screen,
        // a large font or display size), the bookmark and panel go into More
        // first; if that still doesn't fit, only the Bible picker stays beside
        // More, which then holds listening and reading settings too (owner's
        // call, 2 Dec 2026), so the chapter's name keeps its size. Labels grow
        // only up to 1.3× (as iOS's toolbar).
        val iconWidth = if (maxWidth < 360.dp) 32.dp else 38.dp
        val titleStyle = cappedStyle(MaterialTheme.typography.titleMedium)
        val bibleStyle = cappedStyle(MaterialTheme.typography.labelLarge)
        val measurer = androidx.compose.ui.text.rememberTextMeasurer()
        val density = androidx.compose.ui.platform.LocalDensity.current
        val fontScale = density.fontScale
        val title = state.chapterId.description(language)
        val bibleLabel = (state.chapter?.translation?.abbreviation ?: state.bible.id) +
            (if (state.parallelBible != null && state.parallelBible != state.bible || state.showsOriginal) " | ORIG" else "")
        val (overflow, compact) = remember(title, bibleLabel, titleStyle, bibleStyle, maxWidth, iconWidth, showsListen, listening != null, showsPanelToggle, density) {
            fun textWidth(text: String, style: androidx.compose.ui.text.TextStyle) = with(density) {
                measurer.measure(text, style.copy(fontWeight = FontWeight.SemiBold), maxLines = 1, softWrap = false).size.width.toDp()
            }
            val button = iconWidth + 2.dp
            val chapter = 8.dp + button * 2 + textWidth(title, titleStyle) + 8.dp
            val bible = 8.dp + textWidth(bibleLabel, bibleStyle) + 16.dp
            val listenButton = if (showsListen && listening != null) button else 0.dp
            val panel = if (showsPanelToggle) button else 0.dp
            val everything = chapter + 6.dp + bible + button /* bookmark */ + listenButton + button /* Aa */ + panel
            val withMore = chapter + 6.dp + bible + listenButton + button /* Aa */ + button /* More */
            val overflow = everything > maxWidth
            overflow to (overflow && withMore > maxWidth)
        }
        // The chapter's capsule takes whatever the buttons leave (no weighted
        // spacer to share it with), its name shrinking a little before it's cut.
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween) {
            Capsule(Modifier.weight(1f, fill = false)) {
                ControlButton(stringResource(R.string.previous_chapter), iconWidth, enabled = state.chapterId.previous != null, onClick = onPrevious) {
                    Text("‹", color = colors.text, fontSize = 24.sp)
                }
                val pick = stringResource(R.string.choose_book_and_chapter)
                Text(
                    state.chapterId.description(language),
                    style = titleStyle,
                    fontWeight = FontWeight.SemiBold,
                    color = colors.text,
                    maxLines = 1,
                    softWrap = false,
                    overflow = TextOverflow.Ellipsis,
                    autoSize = androidx.compose.foundation.text.TextAutoSize.StepBased(
                        minFontSize = (12f / fontScale).sp,
                        maxFontSize = titleStyle.fontSize,
                        stepSize = 0.5.sp,
                    ),
                    modifier = Modifier
                        .weight(1f, fill = false)
                        .widthIn(max = if (overflow && !compact) 130.dp else 200.dp)
                        .clickable(role = Role.Button, onClick = onChapterPicker)
                        .semantics { contentDescription = pick }
                        .padding(horizontal = 4.dp, vertical = 8.dp),
                )
                ControlButton(stringResource(R.string.next_chapter), iconWidth, enabled = state.chapterId.next != null, onClick = onNext) {
                    Text("›", color = colors.text, fontSize = 24.sp)
                }
            }
            Spacer(Modifier.width(6.dp))
            Capsule {
                BibleMenu(state, showsOriginalItem, onChooseBible, onMoreBibles, onToggleOriginal, onReadInParallel)
                if (!overflow) BookmarkButton(state.isChapterBookmarked, iconWidth, onBookmark)
                val current = listening?.state
                val playingHere = current != null && current.isPlaying && current.chapter == state.chapterId && current.bible == state.bible
                val toggleListening = {
                    if (listening != null && current != null) {
                        if (current.isActive && current.chapter == state.chapterId && current.bible == state.bible) listening.controls.toggle()
                        else listening.controls.play(state.bible, state.chapterId)
                    }
                }
                if (!compact) {
                    if (showsListen && listening != null) {
                        ControlButton(
                            stringResource(if (playingHere) R.string.pause_listening else R.string.listen_to_chapter),
                            iconWidth,
                            onClick = toggleListening,
                        ) { if (playingHere) PauseIcon(colors.text, 20.dp) else HeadphonesIcon(colors.text, 20.dp) }
                    }
                    ControlButton(stringResource(R.string.reading_settings), iconWidth, onClick = onSettings) {
                        Text("Aa", color = colors.text, style = titleStyle, maxLines = 1, softWrap = false)
                    }
                }
                if (showsPanelToggle && !overflow) {
                    ControlButton(stringResource(R.string.toggle_study_panel), iconWidth, onClick = onTogglePanel) { SidebarIcon(colors.text) }
                }
                if (overflow) MoreMenu(
                    state.isChapterBookmarked, showsPanelToggle, iconWidth, onBookmark, onTogglePanel,
                    listen = if (compact && showsListen && listening != null) (playingHere to toggleListening) else null,
                    onSettings = if (compact) onSettings else null,
                )
            }
        }
    }
}

/** A rounded, nearly opaque capsule over the page (iOS's glass). */
@Composable
private fun Capsule(modifier: Modifier = Modifier, content: @Composable androidx.compose.foundation.layout.RowScope.() -> Unit) {
    val colors = LocalReaderColors.current
    Row(
        modifier
            .background(colors.surface.copy(alpha = 0.94f), RoundedCornerShape(50))
            .border(BorderStroke(0.5.dp, colors.separator), RoundedCornerShape(50))
            .padding(horizontal = 4.dp)
            .height(44.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(2.dp),
    ) { content() }
}

@Composable
private fun ControlButton(label: String, width: Dp, enabled: Boolean = true, onClick: () -> Unit, icon: @Composable () -> Unit) {
    Box(
        Modifier
            .size(width = width, height = 40.dp)
            .clickable(enabled = enabled, role = Role.Button, onClick = onClick)
            .alpha(if (enabled) 1f else 0.3f)
            .semantics { contentDescription = label },
        contentAlignment = Alignment.Center,
    ) { icon() }
}

@Composable
private fun BookmarkButton(bookmarked: Boolean, width: Dp, onBookmark: () -> Unit) {
    val colors = LocalReaderColors.current
    ControlButton(stringResource(if (bookmarked) R.string.remove_bookmark_short else R.string.add_bookmark_short), width, onClick = onBookmark) {
        BookmarkIcon(if (bookmarked) colors.accent else colors.text, filled = bookmarked)
    }
}

/** Every installed Bible by language (the one being read's first), the Hebrew and Greek, and More Bibles. */
@Composable
private fun BibleMenu(
    state: ReaderUiState,
    showsOriginalItem: Boolean,
    onChooseBible: (InstalledBible) -> Unit,
    onMoreBibles: () -> Unit,
    onToggleOriginal: () -> Unit,
    onReadInParallel: (InstalledBible?) -> Unit,
) {
    val colors = LocalReaderColors.current
    var open by remember { mutableStateOf(false) }
    // The menu's Read in Parallel list, shown in place of the Bibles.
    var parallelList by remember { mutableStateOf(false) }
    val current = state.chapter?.translation
    val parallel = state.parallelBible?.takeIf { it != state.bible }
    val parallelName = state.translations.firstOrNull { it.first == parallel }?.second?.abbreviation
        ?: if (state.showsOriginal) stringResource(R.string.original) else null
    Box {
        val chooseTranslation = stringResource(R.string.choose_translation)
        Text(
            (current?.abbreviation ?: state.bible.id) + (parallelName?.let { " | $it" } ?: ""),
            style = cappedStyle(MaterialTheme.typography.labelLarge),
            fontWeight = FontWeight.SemiBold,
            color = colors.text,
            maxLines = 1,
            softWrap = false,
            modifier = Modifier
                .clickable(role = Role.Button) { open = true }
                .semantics { contentDescription = chooseTranslation }
                .padding(horizontal = 8.dp, vertical = 10.dp),
        )
        DropdownMenu(expanded = open, onDismissRequest = { open = false; parallelList = false }) {
            val mine = (current?.language ?: "en").substringBefore('-')
            fun grouped(list: List<Pair<InstalledBible, com.genesis.core.bible.Translation>>) = list
                .groupBy { it.second.language.substringBefore('-') }
                .toList()
                .sortedWith(compareBy({ it.first != mine }, { it.first }))
            if (parallelList) {
                for ((code, bibles) in grouped(state.translations.filter { it.first != state.bible })) {
                    Text(
                        languageName(code),
                        style = MaterialTheme.typography.labelMedium,
                        color = colors.secondaryText,
                        modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp),
                    )
                    for ((bible, translation) in bibles) {
                        DropdownMenuItem(
                            text = { Text((if (bible == parallel) "✓ " else "") + "${translation.abbreviation} · ${translation.name}") },
                            onClick = {
                                open = false
                                parallelList = false
                                onReadInParallel(bible)
                            },
                        )
                    }
                }
                if (showsOriginalItem) {
                    HorizontalDivider(color = colors.separator)
                    DropdownMenuItem(
                        text = { Text((if (state.showsOriginal) "✓ " else "") + stringResource(R.string.original_hebrew_greek)) },
                        onClick = {
                            open = false
                            parallelList = false
                            if (!state.showsOriginal) onToggleOriginal()
                        },
                    )
                }
                if (parallel != null || state.showsOriginal) {
                    HorizontalDivider(color = colors.separator)
                    DropdownMenuItem(
                        text = { Text(stringResource(R.string.stop_parallel_reading)) },
                        onClick = {
                            open = false
                            parallelList = false
                            onReadInParallel(null)
                        },
                    )
                }
                return@DropdownMenu
            }
            for ((code, bibles) in grouped(state.translations)) {
                Text(
                    languageName(code),
                    style = MaterialTheme.typography.labelMedium,
                    color = colors.secondaryText,
                    modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp),
                )
                for ((bible, translation) in bibles) {
                    DropdownMenuItem(
                        text = { Text((if (bible == state.bible) "✓ " else "") + "${translation.abbreviation} · ${translation.name}") },
                        onClick = {
                            open = false
                            onChooseBible(bible)
                        },
                    )
                }
            }
            HorizontalDivider(color = colors.separator)
            DropdownMenuItem(
                text = { Text(stringResource(R.string.read_in_parallel) + "  ›") },
                onClick = { parallelList = true },
            )
            HorizontalDivider(color = colors.separator)
            DropdownMenuItem(
                text = { Text(stringResource(R.string.more_bibles), color = colors.accent) },
                onClick = {
                    open = false
                    onMoreBibles()
                },
            )
        }
    }
}

@Composable
private fun MoreMenu(
    bookmarked: Boolean,
    showsPanelToggle: Boolean,
    width: Dp,
    onBookmark: () -> Unit,
    onTogglePanel: () -> Unit,
    /** Compact only: whether this chapter is playing, and play/pause. */
    listen: Pair<Boolean, () -> Unit>? = null,
    /** Compact only: reading settings (Aa). */
    onSettings: (() -> Unit)? = null,
) {
    val colors = LocalReaderColors.current
    var open by remember { mutableStateOf(false) }
    Box {
        ControlButton(stringResource(R.string.more), width, onClick = { open = true }) {
            Text("⋯", color = colors.text, fontSize = 20.sp)
        }
        DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
            if (listen != null) {
                DropdownMenuItem(
                    text = { Text(stringResource(if (listen.first) R.string.pause_listening else R.string.listen_to_chapter)) },
                    leadingIcon = { if (listen.first) PauseIcon(colors.text, 18.dp) else HeadphonesIcon(colors.text, 18.dp) },
                    onClick = { open = false; listen.second() },
                )
            }
            if (onSettings != null) {
                DropdownMenuItem(
                    text = { Text(stringResource(R.string.reading_settings)) },
                    leadingIcon = { Text("Aa", color = colors.text, style = MaterialTheme.typography.titleSmall) },
                    onClick = { open = false; onSettings() },
                )
            }
            DropdownMenuItem(
                text = { Text(stringResource(if (bookmarked) R.string.remove_bookmark else R.string.add_bookmark_menu)) },
                onClick = { open = false; onBookmark() },
            )
            if (showsPanelToggle) {
                DropdownMenuItem(text = { Text(stringResource(R.string.study_panel)) }, onClick = { open = false; onTogglePanel() })
            }
        }
    }
}

/** A bookmark: outlined, or filled while the chapter is bookmarked. */
@Composable
internal fun BookmarkIcon(color: Color, filled: Boolean) {
    Canvas(Modifier.size(width = 14.dp, height = 19.dp)) {
        val path = Path().apply {
            moveTo(0f, 0f)
            lineTo(size.width, 0f)
            lineTo(size.width, size.height)
            lineTo(size.width / 2, size.height * 0.72f)
            lineTo(0f, size.height)
            close()
        }
        if (filled) drawPath(path, color) else drawPath(path, color, style = Stroke(width = 1.6.dp.toPx()))
    }
}

/** The study panel's toggle: a rectangle with its right-hand column. */
@Composable
private fun SidebarIcon(color: Color) {
    Canvas(Modifier.size(width = 20.dp, height = 16.dp)) {
        val stroke = 1.6.dp.toPx()
        drawRoundRect(color, style = Stroke(stroke), cornerRadius = androidx.compose.ui.geometry.CornerRadius(3.dp.toPx()))
        val x = size.width * 0.62f
        drawLine(color, androidx.compose.ui.geometry.Offset(x, 0f), androidx.compose.ui.geometry.Offset(x, size.height), stroke)
    }
}

/** [style] grown with the system font only up to [maxScale], as iOS's toolbar text. */
@Composable
private fun cappedStyle(style: androidx.compose.ui.text.TextStyle, maxScale: Float = 1.3f): androidx.compose.ui.text.TextStyle {
    val fontScale = androidx.compose.ui.platform.LocalDensity.current.fontScale
    if (fontScale <= maxScale || !style.fontSize.isSp) return style
    return style.copy(fontSize = (style.fontSize.value * maxScale / fontScale).sp)
}
