import SwiftUI

/// Settings › Replies to Your Feedback (and Home's card, and the push):
/// what the person sent, and the Versely team's answers (VRS-25).
struct FeedbackRepliesView: View {
    @Environment(FeedbackReplies.self) private var feedbackReplies
    @Environment(\.palette) private var palette
    /// Replies that were new when the screen opened keep their mark while it's open.
    @State private var newOnOpen: Set<UUID> = []

    var body: some View {
        List {
            ThemedRows {
                if feedbackReplies.threads.isEmpty {
                    Section {
                        QuietEmptyState(
                            systemImage: "envelope.open",
                            title: String(localized: "No replies yet"),
                            message: String(localized: "When the Versely team answers something you sent from Send Feedback, you'll find it here.")
                        )
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                    }
                    .listRowBackground(palette.surface)
                } else {
                    ForEach(feedbackReplies.threads) { thread in
                        Section {
                            sent(thread)
                            ForEach(thread.replies) { reply in
                                replyRow(reply)
                            }
                        }
                        .listRowBackground(palette.surface)
                    }
                }
            }
        }
        .themedScreen()
        .navigationTitle("Replies to Your Feedback")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await feedbackReplies.refresh(force: true) }
        .task {
            newOnOpen = Set(feedbackReplies.replies.map(\.id)).subtracting(feedbackReplies.seen)
            feedbackReplies.markAllSeen()
            await feedbackReplies.refresh(force: true)
            feedbackReplies.markAllSeen()
        }
    }

    private func sent(_ thread: FeedbackThread) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label {
                Text("You wrote · \(thread.sentAt.formatted(date: .abbreviated, time: .omitted))")
            } icon: {
                Image(systemName: thread.category.systemImage)
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(palette.secondaryText)
            Text(thread.message)
                .font(.subheadline)
                .foregroundStyle(palette.secondaryText)
                .lineLimit(6)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private func replyRow(_ reply: FeedbackReply) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("Versely team")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(palette.accent)
                if newOnOpen.contains(reply.id) {
                    Text("New")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(palette.accent.opacity(0.15), in: Capsule())
                        .foregroundStyle(palette.accent)
                }
                Spacer(minLength: 0)
                Text(reply.repliedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
            }
            Text(reply.reply)
                .font(.body)
                .foregroundStyle(palette.text)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("feedbackReplies.reply")
    }
}

/// Home: "The Versely team replied to you", while a reply is unread.
struct FeedbackReplyCard: View {
    @Environment(FeedbackReplies.self) private var feedbackReplies
    @Environment(AppRouter.self) private var router
    @Environment(\.palette) private var palette

    var body: some View {
        Button {
            router.open(.feedbackReplies)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "envelope.badge")
                    .font(.title2)
                    .foregroundStyle(palette.accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text("The Versely team replied")
                        .font(.headline)
                        .foregroundStyle(palette.text)
                    Text("Thank you for your feedback. Tap to read our reply.")
                        .font(.subheadline)
                        .foregroundStyle(palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Text(feedbackReplies.unseenCount, format: .number)
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(palette.background)
                    .frame(minWidth: 22, minHeight: 22)
                    .background(palette.accent, in: Capsule())
                    .accessibilityHidden(true)
                Image(systemName: "chevron.right")
                    .foregroundStyle(palette.secondaryText)
            }
            .padding(18)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("home.feedbackReplies")
    }
}
