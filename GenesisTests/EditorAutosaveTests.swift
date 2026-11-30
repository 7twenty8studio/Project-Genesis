import Testing
@testable import Genesis

@Suite("Editor autosave")
struct EditorAutosaveTests {
    @Test func nothingToSaveBeforeTheEditorOpens() {
        let draft = EditorDraft<[String]>()
        #expect(!draft.needsSave(["Title", "Body"]))
    }

    @Test func openingSavesNothing() {
        var draft = EditorDraft<[String]>()
        draft.start(["Title", "Body"])
        #expect(!draft.needsSave(["Title", "Body"]))
    }

    @Test func aChangeNeedsASaveUntilItIsSaved() {
        var draft = EditorDraft<[String]>()
        draft.start(["", ""])
        let typed = ["", "Grace"]
        #expect(draft.needsSave(typed))
        draft.didSave(typed)
        #expect(!draft.needsSave(typed))
        #expect(draft.needsSave(["", "Grace and peace"]))
    }

    @Test func reopeningKeepsWhatWasLastSaved() {
        var draft = EditorDraft<[String]>()
        draft.start(["a"])
        draft.didSave(["b"])
        draft.start(["a"])
        #expect(!draft.needsSave(["b"]))
        #expect(draft.needsSave(["a"]))
    }

    @Test func typingBackToTheSavedTextNeedsNoSave() {
        var draft = EditorDraft<[String]>()
        draft.start(["Body"])
        #expect(draft.needsSave(["Body!"]))
        #expect(!draft.needsSave(["Body"]))
    }
}
