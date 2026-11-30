package com.genesis.app.journal

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import com.genesis.core.domain.journal.EditorDraft
import kotlinx.coroutines.delay

/**
 * Saves an open editor by itself, as `.autosaves` on iOS: a moment after
 * typing pauses, and at once when Versely leaves the screen (another app,
 * Home, a call), so nothing written is lost if Android then closes the app.
 * Closing the editor still does its own full save. [save] must never
 * discard an empty draft: that's for closing.
 */
@Composable
internal fun <T> EditorAutosave(key: Any, value: T, save: (T) -> Unit) {
    val draft = remember(key) { EditorDraft<T>().apply { start(value) } }
    val current by rememberUpdatedState(value)
    val currentSave by rememberUpdatedState(save)
    fun saveIfNeeded() {
        val now = current
        if (!draft.needsSave(now)) return
        currentSave(now)
        draft.didSave(now)
    }
    LaunchedEffect(key, value) {
        if (!draft.needsSave(value)) return@LaunchedEffect
        delay(EditorDraft.DELAY_MILLIS)
        saveIfNeeded()
    }
    LifecycleEventEffect(Lifecycle.Event.ON_STOP) { saveIfNeeded() }
}
