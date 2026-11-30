import StoreKit
import SwiftUI
import UIKit

/// Shows Apple's rating prompt a moment after a good moment, when the rule
/// allows it and nothing else is going on: never during setup or the morning
/// welcome, while Versely is in the background, or while the Bible is read
/// aloud (VRS-23).
struct ReviewPromptPresenter: ViewModifier {
    /// Setup is done and no full-screen welcome is showing.
    let isReady: Bool

    @Environment(ReadingProgress.self) private var progress
    @Environment(AudioPlayerService.self) private var audio
    @Environment(\.requestReview) private var requestReview
    @State private var prompter = ReviewPrompter.shared

    func body(content: Content) -> some View {
        content
            .onAppear { prompter.noteLaunch() }
            .task { prompter.build = await ReviewBuild.detect() }
            .task(id: prompter.request) {
                guard prompter.request != nil else { return }
                try? await Task.sleep(for: ReviewPromptRule.delay)
                prompter.build = await ReviewBuild.detect()
                guard !Task.isCancelled else { return }
                // Read now, not when the moment happened.
                guard isReady, UIApplication.shared.applicationState == .active, !audio.isPlaying,
                      prompter.shouldAsk(readingDays: progress.readingDays) else { return }
                prompter.didAsk()
                requestReview()
            }
    }
}

extension View {
    func reviewPrompts(isReady: Bool) -> some View {
        modifier(ReviewPromptPresenter(isReady: isReady))
    }
}
