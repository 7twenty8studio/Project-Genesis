import Foundation
import Testing
@testable import Genesis

/// Replies to feedback (VRS-25): threads, what's new, when to ask.
struct FeedbackRepliesTests {
    private let first = UUID()
    private let second = UUID()

    private func reply(_ feedback: UUID, at hours: Double, category: String? = "bug", id: UUID = UUID()) -> FeedbackReply {
        FeedbackReply(
            id: id,
            feedbackID: feedback,
            repliedAt: Date(timeIntervalSince1970: 1_800_000_000 + hours * 3600),
            reply: "Thanks!",
            category: category,
            feedback: "Can I highlight one word?",
            sentAt: Date(timeIntervalSince1970: 1_800_000_000)
        )
    }

    @Test func repliesGroupByMessageMostRecentlyAnsweredFirst() {
        let replies = [reply(first, at: 1), reply(second, at: 5), reply(first, at: 3, category: "idea")]
        let threads = FeedbackReplyRules.threads(replies)
        #expect(threads.map(\.feedbackID) == [second, first])
        let older = threads[1]
        #expect(older.replies.map(\.repliedAt) == older.replies.map(\.repliedAt).sorted())
        #expect(older.category == .bug)
        #expect(older.message == "Can I highlight one word?")
    }

    @Test func anUnknownCategoryReadsAsSomethingElse() {
        let threads = FeedbackReplyRules.threads([reply(first, at: 1, category: "praise")])
        #expect(threads.first?.category == .other)
    }

    @Test func unseenCountsOnlyRepliesNotOpened() {
        let opened = UUID()
        let replies = [reply(first, at: 1, id: opened), reply(first, at: 2), reply(second, at: 3)]
        #expect(FeedbackReplyRules.unseen(replies, seen: [opened]) == 2)
        #expect(FeedbackReplyRules.unseen([], seen: [opened]) == 0)
    }

    @Test func asksOnlyWithSomethingToFindAndNotTooOften() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(!FeedbackReplyRules.shouldCheck(hasSentFeedback: false, signedIn: false, lastChecked: nil, now: now, force: true))
        #expect(FeedbackReplyRules.shouldCheck(hasSentFeedback: true, signedIn: false, lastChecked: nil, now: now, force: false))
        #expect(FeedbackReplyRules.shouldCheck(hasSentFeedback: false, signedIn: true, lastChecked: nil, now: now, force: false))
        let recently = now.addingTimeInterval(-3600)
        #expect(!FeedbackReplyRules.shouldCheck(hasSentFeedback: true, signedIn: true, lastChecked: recently, now: now, force: false))
        #expect(FeedbackReplyRules.shouldCheck(hasSentFeedback: true, signedIn: true, lastChecked: recently, now: now, force: true))
        let longAgo = now.addingTimeInterval(-7 * 3600)
        #expect(FeedbackReplyRules.shouldCheck(hasSentFeedback: true, signedIn: false, lastChecked: longAgo, now: now, force: false))
        // A clock moved back doesn't stop the checks.
        #expect(FeedbackReplyRules.shouldCheck(hasSentFeedback: true, signedIn: false, lastChecked: now.addingTimeInterval(3600), now: now, force: false))
    }

    @Test @MainActor func theReplyKeyIsMadeOnceAndRemembered() {
        let defaults = UserDefaults(suiteName: "FeedbackRepliesTests-\(UUID().uuidString)")!
        let replies = FeedbackReplies(auth: nil, defaults: defaults, isEnabled: false)
        #expect(!replies.hasSentFeedback)
        let key = replies.replyKey()
        #expect(replies.hasSentFeedback)
        #expect(replies.replyKey() == key)
        #expect(FeedbackReplies(auth: nil, defaults: defaults, isEnabled: false).replyKey() == key)
    }

    @Test func theFeedbackLinkOpensReplies() {
        #expect(GenesisLink.feedbackReplies.absoluteString == "versely://feedback")
    }
}
