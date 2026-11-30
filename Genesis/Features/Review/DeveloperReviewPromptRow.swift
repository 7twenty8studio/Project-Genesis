#if DEBUG
import SwiftUI

/// Settings › Developer (Xcode builds only): what the rating prompt
/// remembers on this copy, and a button that forgets it, so it can ask
/// again at the next finished chapter (VRS-27).
struct DeveloperReviewPromptRow: View {
    @Environment(\.palette) private var palette
    @State private var prompter = ReviewPrompter.shared
    @State private var status = ""
    @State private var didReset = false

    var body: some View {
        Button {
            prompter.resetTestRecord()
            didReset = true
            refresh()
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "Reset Rating Prompt")
                        .foregroundStyle(palette.accent)
                    Text(verbatim: status)
                        .font(.footnote)
                        .foregroundStyle(palette.secondaryText)
                }
                Spacer()
                if didReset {
                    Image(systemName: "checkmark")
                        .foregroundStyle(palette.accent)
                        .transition(.opacity)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityIdentifier("settings.resetReviewPrompt")
        .task { refresh() }
    }

    private func refresh() {
        let record = prompter.record
        if let asked = record.lastAskedAt {
            let date = asked.formatted(date: .abbreviated, time: .shortened)
            status = "Asked in \(record.lastAskedVersion ?? "?") on \(date). Asks again next version, 30+ days later."
        } else if didReset {
            status = "Reset. Finish a chapter (5+ reading days on this phone) and it asks about 1.5 s later."
        } else {
            status = "Not asked yet on this copy."
        }
    }
}
#endif
