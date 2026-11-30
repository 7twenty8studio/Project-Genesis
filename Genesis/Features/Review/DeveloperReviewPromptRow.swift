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
    @State private var lastRequest: String?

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

        Button {
            prompter.didAsk()
            lastRequest = ReviewRequest.show()
            didReset = false
            refresh()
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: "Show Rating Prompt Now")
                    .foregroundStyle(palette.accent)
                if let lastRequest {
                    Text(verbatim: lastRequest)
                        .font(.footnote)
                        .foregroundStyle(palette.secondaryText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityIdentifier("settings.showReviewPrompt")
    }

    private func refresh() {
        let record = prompter.record
        if let asked = record.lastAskedAt {
            let date = asked.formatted(date: .abbreviated, time: .shortened)
            status = "Asked Apple in \(record.lastAskedVersion ?? "?") on \(date). No pop-up? Check iPhone Settings › Apps › App Store › In-App Ratings & Reviews."
        } else if didReset {
            status = "Reset. The next finished chapter asks about 1.5 s later, whatever the day rules say (until Versely closes)."
        } else {
            status = "Not asked yet on this copy."
        }
    }
}
#endif
