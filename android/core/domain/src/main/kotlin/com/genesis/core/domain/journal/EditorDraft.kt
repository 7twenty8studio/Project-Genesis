package com.genesis.core.domain.journal

/**
 * What an open editor last saved, so an autosave happens only when something
 * changed since, as EditorDraft on iOS.
 */
class EditorDraft<T> {
    var saved: T? = null
        private set
    private var started = false

    /** The editor opened showing [value]: nothing to save yet. */
    fun start(value: T) {
        if (started) return
        saved = value
        started = true
    }

    /** True once the editor has opened and [value] differs from what was last saved. */
    fun needsSave(value: T): Boolean = started && value != saved

    fun didSave(value: T) {
        saved = value
        started = true
    }

    companion object {
        /** How long typing pauses before the editor saves by itself. */
        const val DELAY_MILLIS = 2_000L
    }
}
