package com.genesis.core.domain.journal

import kotlin.test.Test
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class EditorDraftTest {
    @Test fun nothingToSaveBeforeTheEditorOpens() {
        assertFalse(EditorDraft<List<String>>().needsSave(listOf("Title", "Body")))
    }

    @Test fun openingSavesNothing() {
        val draft = EditorDraft<List<String>>()
        draft.start(listOf("Title", "Body"))
        assertFalse(draft.needsSave(listOf("Title", "Body")))
    }

    @Test fun aChangeNeedsASaveUntilItIsSaved() {
        val draft = EditorDraft<List<String>>()
        draft.start(listOf("", ""))
        val typed = listOf("", "Grace")
        assertTrue(draft.needsSave(typed))
        draft.didSave(typed)
        assertFalse(draft.needsSave(typed))
        assertTrue(draft.needsSave(listOf("", "Grace and peace")))
    }

    @Test fun reopeningKeepsWhatWasLastSaved() {
        val draft = EditorDraft<List<String>>()
        draft.start(listOf("a"))
        draft.didSave(listOf("b"))
        draft.start(listOf("a"))
        assertFalse(draft.needsSave(listOf("b")))
        assertTrue(draft.needsSave(listOf("a")))
    }

    @Test fun typingBackToTheSavedTextNeedsNoSave() {
        val draft = EditorDraft<List<String>>()
        draft.start(listOf("Body"))
        assertTrue(draft.needsSave(listOf("Body!")))
        assertFalse(draft.needsSave(listOf("Body")))
    }
}
