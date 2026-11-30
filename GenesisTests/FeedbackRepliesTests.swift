import Foundation
import Testing
@testable import Genesis

/// Feedback tickets (VRS-25): lists, what's new, answers, when to ask.
struct FeedbackRepliesTests {
    private let first = UUID()
    private let second = UUID()
    private let base = Date(timeIntervalSince1970: 1_800_000_000)

    private func message(at hours: Double, fromSender: Bool = false, id: UUID = UUID()) -> FeedbackMessage {
        FeedbackMessage(id: id, at: base.addingTimeInterval(hours * 3600), text: "Thanks!", fromSender: fromSender)
    }

    private func ticket(_ id: UUID, status: FeedbackTicketStatus = .open, category: String? = "bug", messages: [FeedbackMessage] = []) -> FeedbackTicket {
        FeedbackTicket(id: id, category: category, message: "Can I highlight one word?", sentAt: base, status: status, messages: messages)
    }

    @Test func openAndResolvedListsMostRecentActivityFirst() {
        let quiet = ticket(first, messages: [message(at: 1)])
        let busy = ticket(second, status: .waiting, messages: [message(at: 5)])
        let done = ticket(UUID(), status: .resolved, messages: [message(at: 9)])
        let all = [quiet, done, busy]
        #expect(FeedbackReplyRules.tickets(all, in: .open).map(\.id) == [second, first])
        #expect(FeedbackReplyRules.tickets(all, in: .resolved).map(\.id) == [done.id])
        #expect(FeedbackReplyRules.sorted(all).first?.id == done.id)
    }

    @Test func anUnansweredTicketCountsFromWhenItWasSent() {
        let fresh = ticket(first)
        #expect(fresh.lastActivity == base)
        #expect(fresh.teamReplies.isEmpty)
    }

    @Test func anUnknownCategoryReadsAsSomethingElse() {
        #expect(ticket(first, category: "praise").kind == .other)
        #expect(ticket(first, category: nil).kind == .other)
        #expect(ticket(first, category: "idea").kind == .idea)
    }

    @Test func unseenCountsOnlyTheTeamsRepliesNotOpened() {
        let opened = UUID()
        let mine = message(at: 2, fromSender: true)
        let tickets = [
            ticket(first, messages: [message(at: 1, id: opened), mine, message(at: 3)]),
            ticket(second, status: .resolved, messages: [message(at: 4)]),
        ]
        #expect(FeedbackReplyRules.unseen(tickets, seen: [opened]) == 2)
        #expect(FeedbackReplyRules.unseen(in: tickets[0], seen: [opened]) == 1)
        #expect(FeedbackReplyRules.unseen([], seen: [opened]) == 0)
    }

    @Test func answersAreTrimmedAndKeptWithinTheServersLimit() {
        #expect(FeedbackReplyRules.replyText("  Through the Bible in a year \n") == "Through the Bible in a year")
        #expect(FeedbackReplyRules.replyText(" \n ") == nil)
        #expect(FeedbackReplyRules.replyText(String(repeating: "a", count: 2000)) != nil)
        #expect(FeedbackReplyRules.replyText(String(repeating: "a", count: 2001)) == nil)
    }

    @Test func answeringMovesTheTicketBackToInProgress() {
        let id = UUID()
        let waiting = ticket(first, status: .waiting, messages: [message(at: 1)])
        let answered = FeedbackReplyRules.replied(waiting, id: id, text: "Plan 2", at: base.addingTimeInterval(7200))
        #expect(answered.status == .inProgress)
        #expect(answered.messages.last?.id == id)
        #expect(answered.messages.last?.fromSender == true)
        #expect(answered.lastActivity == base.addingTimeInterval(7200))
    }

    @Test func resolvingAndReopening() {
        let resolved = FeedbackReplyRules.resolved(ticket(first, status: .inProgress), true)
        #expect(resolved.status == .resolved)
        #expect(FeedbackReplyRules.resolved(resolved, false).status == .open)
    }

    @Test func statusesMatchTheServer() {
        #expect(FeedbackTicketStatus.allCases.map(\.rawValue) == ["open", "in_progress", "waiting", "resolved"])
        #expect(FeedbackTicketStatus(rawValue: "in_progress") == .inProgress)
    }

    @Test func theServersSentencesBecomeTheAppsOwn() {
        #expect(FeedbackTicketError(serverMessage: "Too many replies today. Try again tomorrow.") == .tooMany)
        #expect(FeedbackTicketError(serverMessage: "Write between 1 and 2000 characters.") == .invalidReply)
        #expect(FeedbackTicketError(serverMessage: "Not your feedback.") == .failed)
    }

    @Test func asksOnlyWithSomethingToFindAndNotTooOften() {
        let now = base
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

    @Test @MainActor func olderSavedRepliesMakeWayForTickets() {
        let defaults = UserDefaults(suiteName: "FeedbackRepliesTests-\(UUID().uuidString)")!
        defaults.set(Data("[]".utf8), forKey: "feedback.replies")
        defaults.set(Date.now, forKey: "feedback.repliesChecked")
        let replies = FeedbackReplies(auth: nil, defaults: defaults, isEnabled: false)
        #expect(replies.tickets.isEmpty)
        #expect(defaults.object(forKey: "feedback.replies") == nil)
        #expect(defaults.object(forKey: "feedback.repliesChecked") == nil)
    }

    @Test func theFeedbackLinkOpensReplies() {
        #expect(GenesisLink.feedbackReplies.absoluteString == "versely://feedback")
    }
}
