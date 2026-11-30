import SwiftUI

/// What an open editor last saved, so a save happens only when something
/// changed since (pure; the rule behind `EditorAutosave`).
struct EditorDraft<Value: Equatable>: Equatable {
    private(set) var saved: Value?

    /// The editor opened showing `value`: nothing to save yet.
    mutating func start(_ value: Value) {
        if saved == nil { saved = value }
    }

    /// True once the editor has opened and `value` differs from what was
    /// last saved.
    func needsSave(_ value: Value) -> Bool {
        guard let saved else { return false }
        return value != saved
    }

    mutating func didSave(_ value: Value) {
        saved = value
    }
}

/// Saves an open editor by itself: a moment after typing pauses, and at once
/// when Versely leaves the screen (another app, the Home Screen, a call), so
/// nothing written is lost if iOS then closes the app. Closing the editor
/// still does its own full save.
struct EditorAutosave<Value: Hashable>: ViewModifier {
    /// Everything the person can change in the editor; a change schedules a save.
    let value: Value
    let delay: Duration
    let save: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    @State private var draft = EditorDraft<Value>()

    func body(content: Content) -> some View {
        content
            .onAppear { draft.start(value) }
            .task(id: value) {
                guard draft.needsSave(value) else { return }
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled else { return }
                saveIfNeeded()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { saveIfNeeded() }
            }
    }

    private func saveIfNeeded() {
        guard draft.needsSave(value) else { return }
        save()
        draft.didSave(value)
    }
}

extension View {
    /// Saves the editor a moment after `value` stops changing, and whenever
    /// the app leaves the screen. `save` must never discard an empty draft:
    /// that's for closing the editor.
    func autosaves<Value: Hashable>(_ value: Value, after delay: Duration = .seconds(2), save: @escaping () -> Void) -> some View {
        modifier(EditorAutosave(value: value, delay: delay, save: save))
    }
}
