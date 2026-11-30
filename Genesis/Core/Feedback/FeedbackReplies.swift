import Foundation
import Observation

/// One reply from the Versely team to something the person sent from
/// Settings › Send Feedback (VRS-25). Read through my_feedback_replies().
struct FeedbackReply: Identifiable, Codable, Sendable, Equatable {
    let id: UUID
    let feedbackID: UUID
    let repliedAt: Date
    let reply: String
    let category: String?
    /// What the person wrote.
    let feedback: String
    let sentAt: Date
}

/// A message the person sent and the replies to it, oldest reply first.
struct FeedbackThread: Identifiable, Sendable, Equatable {
    let feedbackID: UUID
    let category: FeedbackCategory
    let message: String
    let sentAt: Date
    let replies: [FeedbackReply]

    var id: UUID { feedbackID }
    var lastReplyAt: Date { replies.last?.repliedAt ?? sentAt }
}

/// The rules, pure (Swift Testing): threads, what's new, when to ask again.
enum FeedbackReplyRules {
    /// How long a check lasts: replies are rare, and a push asks at once.
    static let checkInterval: TimeInterval = 6 * 60 * 60

    /// One thread per message, the most recently answered first.
    static func threads(_ replies: [FeedbackReply]) -> [FeedbackThread] {
        Dictionary(grouping: replies, by: \.feedbackID)
            .compactMap { id, group -> FeedbackThread? in
                let sorted = group.sorted { $0.repliedAt < $1.repliedAt }
                guard let first = sorted.first else { return nil }
                return FeedbackThread(
                    feedbackID: id,
                    category: first.category.flatMap(FeedbackCategory.init(rawValue:)) ?? .other,
                    message: first.feedback,
                    sentAt: first.sentAt,
                    replies: sorted
                )
            }
            .sorted { $0.lastReplyAt > $1.lastReplyAt }
    }

    /// Replies the person hasn't opened yet.
    static func unseen(_ replies: [FeedbackReply], seen: Set<UUID>) -> Int {
        replies.count(where: { !seen.contains($0.id) })
    }

    /// Ask the server only when there's something to find: feedback sent from
    /// this device, or an account (which may have sent from another one).
    static func shouldCheck(hasSentFeedback: Bool, signedIn: Bool, lastChecked: Date?, now: Date, force: Bool) -> Bool {
        guard hasSentFeedback || signedIn else { return false }
        if force { return true }
        guard let lastChecked else { return true }
        return now.timeIntervalSince(lastChecked) >= checkInterval || now < lastChecked
    }
}

/// Replies to the person's feedback: kept on the device (so they show
/// offline), checked on launch and return to the app (at most every six
/// hours), at once after a push, and marked seen when opened. Signed-out
/// senders are found by a random reply key this device sends with each
/// message; nobody else can look it up.
@MainActor
@Observable
final class FeedbackReplies {
    private(set) var replies: [FeedbackReply]
    private(set) var seen: Set<UUID>
    /// Feedback was sent from this device (it has a reply key).
    private(set) var hasSentFeedback: Bool

    var threads: [FeedbackThread] { FeedbackReplyRules.threads(replies) }
    var unseenCount: Int { FeedbackReplyRules.unseen(replies, seen: seen) }

    /// The push's sentence: also a key in the string catalog, so the push
    /// (ops-dashboard REPLY_PUSH_KEY) reads in the person's language.
    static var pushText: String {
        String(localized: "We replied to your feedback. Tap to read it.", comment: "Push notification for a reply to feedback; ops.ts REPLY_PUSH_KEY")
    }

    @ObservationIgnored private let auth: AuthService?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let isEnabled: Bool
    @ObservationIgnored private var checking = false

    private enum Keys {
        static let replyKey = "feedback.replyKey"
        static let seen = "feedback.seenReplies"
        static let cache = "feedback.replies"
        static let lastChecked = "feedback.repliesChecked"
    }

    init(auth: AuthService?, defaults: UserDefaults = .standard, isEnabled: Bool = true) {
        self.auth = auth
        self.defaults = defaults
        self.isEnabled = isEnabled
        hasSentFeedback = defaults.string(forKey: Keys.replyKey) != nil
        seen = Set((defaults.stringArray(forKey: Keys.seen) ?? []).compactMap(UUID.init(uuidString:)))
        replies = (defaults.data(forKey: Keys.cache)).flatMap { try? JSONDecoder().decode([FeedbackReply].self, from: $0) } ?? []
    }

    /// This device's reply key, made the first time feedback is sent.
    func replyKey() -> UUID {
        if let saved = defaults.string(forKey: Keys.replyKey), let key = UUID(uuidString: saved) { return key }
        let key = UUID()
        defaults.set(key.uuidString, forKey: Keys.replyKey)
        hasSentFeedback = true
        return key
    }

    /// Asks the server for replies (see `FeedbackReplyRules.shouldCheck`).
    func refresh(force: Bool = false) async {
        guard isEnabled, !checking, let auth, let client = auth.client else { return }
        let last = defaults.object(forKey: Keys.lastChecked) as? Date
        guard FeedbackReplyRules.shouldCheck(hasSentFeedback: hasSentFeedback, signedIn: auth.isSignedIn, lastChecked: last, now: .now, force: force) else { return }
        checking = true
        defer { checking = false }
        do {
            var token: String?
            if auth.isSignedIn { token = try? await auth.accessToken() }
            let key = defaults.string(forKey: Keys.replyKey).flatMap(UUID.init(uuidString:))
            var payload: [String: Any] = ["p_reply_key": NSNull()]
            if let key { payload["p_reply_key"] = key.uuidString.lowercased() }
            let body = try JSONSerialization.data(withJSONObject: payload)
            let data = try await client.send("POST", path: "rest/v1/rpc/my_feedback_replies", body: body, accessToken: token)
            let rows = try JSONDecoder().decode([Row].self, from: data)
            apply(rows.compactMap { $0.value })
            defaults.set(Date.now, forKey: Keys.lastChecked)
        } catch {
            // Quietly tried again next time.
        }
    }

    /// Everything shown has been read.
    func markAllSeen() {
        guard unseenCount > 0 else { return }
        seen.formUnion(replies.map(\.id))
        saveSeen()
    }

    private func apply(_ fresh: [FeedbackReply]) {
        replies = fresh
        if let data = try? JSONEncoder().encode(fresh) { defaults.set(data, forKey: Keys.cache) }
        // Forget ids that are gone (a deleted account's, another account's).
        let ids = Set(fresh.map(\.id))
        seen.formIntersection(ids)
        saveSeen()
    }

    private func saveSeen() {
        defaults.set(seen.map(\.uuidString), forKey: Keys.seen)
    }

    /// A my_feedback_replies() row.
    private struct Row: Decodable {
        let reply_id: UUID
        let feedback_id: UUID
        let replied_at: String
        let reply: String
        let category: String?
        let feedback: String?
        let sent_at: String

        var value: FeedbackReply? {
            guard let repliedAt = Timestamp.date(from: replied_at), let sentAt = Timestamp.date(from: sent_at) else { return nil }
            return FeedbackReply(id: reply_id, feedbackID: feedback_id, repliedAt: repliedAt, reply: self.reply, category: category, feedback: feedback ?? "", sentAt: sentAt)
        }
    }
}
