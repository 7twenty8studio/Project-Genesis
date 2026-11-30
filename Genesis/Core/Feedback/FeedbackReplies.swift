import Foundation
import Observation

/// Where a piece of feedback stands, the same in the app, Studio OS and
/// Versely Ops (app_feedback.status, migration 20261204000000).
enum FeedbackTicketStatus: String, Codable, Sendable, CaseIterable {
    case open
    case inProgress = "in_progress"
    case waiting
    case resolved

    var isResolved: Bool { self == .resolved }

    /// What the person sees: the team's side of things, in their words.
    var title: String {
        switch self {
        case .open: String(localized: "Received", comment: "Feedback ticket status: sent, not answered yet")
        case .inProgress: String(localized: "In Progress", comment: "Feedback ticket status")
        case .waiting: String(localized: "Waiting on You", comment: "Feedback ticket status: the team asked the person something")
        case .resolved: String(localized: "Resolved", comment: "Feedback ticket status")
        }
    }

    var systemImage: String {
        switch self {
        case .open: "tray"
        case .inProgress: "hammer"
        case .waiting: "questionmark.bubble"
        case .resolved: "checkmark.circle"
        }
    }
}

/// One message in a ticket after the person's first: the Versely team's
/// replies and the person's own answers.
struct FeedbackMessage: Identifiable, Codable, Sendable, Equatable {
    let id: UUID
    let at: Date
    let text: String
    /// Written by the person in the app (otherwise the Versely team).
    let fromSender: Bool
}

/// Something the person sent from Settings › Send Feedback and the
/// conversation about it (VRS-25 tickets). Read through my_feedback_tickets().
struct FeedbackTicket: Identifiable, Codable, Sendable, Equatable {
    let id: UUID
    let category: String?
    /// What the person wrote first.
    let message: String
    let sentAt: Date
    var status: FeedbackTicketStatus
    var messages: [FeedbackMessage]

    var kind: FeedbackCategory { category.flatMap(FeedbackCategory.init(rawValue:)) ?? .other }
    var lastActivity: Date { messages.last?.at ?? sentAt }
    var teamReplies: [FeedbackMessage] { messages.filter { !$0.fromSender } }
}

/// The two lists people choose between.
enum FeedbackTicketFilter: String, CaseIterable, Identifiable, Sendable {
    case open, resolved
    var id: String { rawValue }
}

/// The rules, pure (Swift Testing): lists, what's new, replies, when to ask again.
enum FeedbackReplyRules {
    /// How long a check lasts: replies are rare, and a push asks at once.
    static let checkInterval: TimeInterval = 6 * 60 * 60
    /// The longest answer the server takes (reply_to_my_feedback).
    static let maxReplyLength = 2000

    /// Most recent activity first.
    static func sorted(_ tickets: [FeedbackTicket]) -> [FeedbackTicket] {
        tickets.sorted { $0.lastActivity > $1.lastActivity }
    }

    static func tickets(_ tickets: [FeedbackTicket], in filter: FeedbackTicketFilter) -> [FeedbackTicket] {
        sorted(tickets).filter { $0.status.isResolved == (filter == .resolved) }
    }

    /// Team replies the person hasn't opened yet (their own answers never count).
    static func unseen(_ tickets: [FeedbackTicket], seen: Set<UUID>) -> Int {
        tickets.reduce(0) { total, ticket in total + unseen(in: ticket, seen: seen) }
    }

    static func unseen(in ticket: FeedbackTicket, seen: Set<UUID>) -> Int {
        ticket.teamReplies.count(where: { !seen.contains($0.id) })
    }

    /// The answer as it's sent: trimmed, and nil when empty or too long.
    static func replyText(_ draft: String) -> String? {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= maxReplyLength else { return nil }
        return text
    }

    /// The ticket once the person's answer is saved: the server moves it to
    /// In Progress (and out of Resolved) at the same moment.
    static func replied(_ ticket: FeedbackTicket, id: UUID, text: String, at: Date) -> FeedbackTicket {
        var next = ticket
        next.messages.append(FeedbackMessage(id: id, at: at, text: text, fromSender: true))
        next.status = .inProgress
        return next
    }

    /// The person marks it resolved, or reopens it.
    static func resolved(_ ticket: FeedbackTicket, _ resolved: Bool) -> FeedbackTicket {
        var next = ticket
        next.status = resolved ? .resolved : .open
        return next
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

/// Why a change to a ticket didn't go through, in the person's language.
enum FeedbackTicketError: LocalizedError, Equatable {
    case notConnected
    case tooMany
    case invalidReply
    case failed

    /// The database's own sentences (reply_to_my_feedback) mapped to ours.
    init(serverMessage: String) {
        if serverMessage.contains("Too many replies") {
            self = .tooMany
        } else if serverMessage.contains("Write between") {
            self = .invalidReply
        } else {
            self = .failed
        }
    }

    var errorDescription: String? {
        switch self {
        case .notConnected: String(localized: "Versely couldn't reach the server. Check your connection and try again.")
        case .tooMany: String(localized: "You've sent a lot of answers today. Try again tomorrow.")
        case .invalidReply: String(localized: "Write between 1 and 2,000 characters.")
        case .failed: String(localized: "That didn't go through. Try again.")
        }
    }
}

/// The person's feedback tickets: kept on the device (so they show offline),
/// checked on launch and return to the app (at most every six hours), at once
/// after a push, and marked seen when opened. From the iPhone people answer
/// the team, mark a ticket resolved (or reopen it) and delete it. Signed-out
/// senders are found by a random reply key this device sends with each
/// message; nobody else can look it up.
@MainActor
@Observable
final class FeedbackReplies {
    private(set) var tickets: [FeedbackTicket]
    private(set) var seen: Set<UUID>
    /// Feedback was sent from this device (it has a reply key).
    private(set) var hasSentFeedback: Bool

    var unseenCount: Int { FeedbackReplyRules.unseen(tickets, seen: seen) }

    func shown(in filter: FeedbackTicketFilter) -> [FeedbackTicket] {
        FeedbackReplyRules.tickets(tickets, in: filter)
    }

    func ticket(_ id: UUID) -> FeedbackTicket? {
        tickets.first { $0.id == id }
    }

    func unseen(in ticket: FeedbackTicket) -> Int {
        FeedbackReplyRules.unseen(in: ticket, seen: seen)
    }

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
        static let cache = "feedback.tickets"
        static let oldCache = "feedback.replies"
        static let lastChecked = "feedback.repliesChecked"
    }

    init(auth: AuthService?, defaults: UserDefaults = .standard, isEnabled: Bool = true) {
        self.auth = auth
        self.defaults = defaults
        self.isEnabled = isEnabled
        hasSentFeedback = defaults.string(forKey: Keys.replyKey) != nil
        seen = Set((defaults.stringArray(forKey: Keys.seen) ?? []).compactMap(UUID.init(uuidString:)))
        let cached = defaults.data(forKey: Keys.cache).flatMap { try? JSONDecoder().decode([FeedbackTicket].self, from: $0) }
        tickets = cached ?? []
        // 1.0.10 kept replies alone; the tickets replace them at the next check, which is due at once.
        if defaults.object(forKey: Keys.oldCache) != nil {
            defaults.removeObject(forKey: Keys.oldCache)
            defaults.removeObject(forKey: Keys.lastChecked)
        }
    }

    /// This device's reply key, made the first time feedback is sent.
    func replyKey() -> UUID {
        if let saved = defaults.string(forKey: Keys.replyKey), let key = UUID(uuidString: saved) { return key }
        let key = UUID()
        defaults.set(key.uuidString, forKey: Keys.replyKey)
        hasSentFeedback = true
        return key
    }

    /// Asks the server for the tickets (see `FeedbackReplyRules.shouldCheck`).
    func refresh(force: Bool = false) async {
        guard isEnabled, !checking, let auth else { return }
        let last = defaults.object(forKey: Keys.lastChecked) as? Date
        guard FeedbackReplyRules.shouldCheck(hasSentFeedback: hasSentFeedback, signedIn: auth.isSignedIn, lastChecked: last, now: .now, force: force) else { return }
        checking = true
        defer { checking = false }
        do {
            let data = try await call("my_feedback_tickets", [:])
            let rows = try JSONDecoder().decode([Row].self, from: data)
            apply(rows.compactMap { $0.value })
            defaults.set(Date.now, forKey: Keys.lastChecked)
        } catch {
            // Quietly tried again next time.
        }
    }

    /// Sends the person's answer to the team.
    func reply(to ticket: FeedbackTicket, text draft: String) async throws {
        guard let text = FeedbackReplyRules.replyText(draft) else { throw FeedbackTicketError.invalidReply }
        let data = try await call("reply_to_my_feedback", ["p_feedback_id": ticket.id.uuidString.lowercased(), "p_message": text])
        let id = (try? JSONDecoder().decode(UUID.self, from: data)) ?? UUID()
        update(FeedbackReplyRules.replied(ticket, id: id, text: text, at: .now))
    }

    /// Marks the ticket resolved, or reopens it.
    func setResolved(_ ticket: FeedbackTicket, _ resolved: Bool) async throws {
        _ = try await call("set_my_feedback_resolved", ["p_feedback_id": ticket.id.uuidString.lowercased(), "p_resolved": resolved])
        update(FeedbackReplyRules.resolved(ticket, resolved))
    }

    /// Deletes the message and its whole conversation, here and on the server.
    func delete(_ ticket: FeedbackTicket) async throws {
        _ = try await call("delete_my_feedback", ["p_feedback_id": ticket.id.uuidString.lowercased()])
        apply(tickets.filter { $0.id != ticket.id })
    }

    /// The ticket's replies have been read.
    func markSeen(_ ticket: FeedbackTicket) {
        let ids = ticket.teamReplies.map(\.id)
        guard !seen.isSuperset(of: ids) else { return }
        seen.formUnion(ids)
        saveSeen()
    }

    /// Every reply shown has been read.
    func markAllSeen() {
        guard unseenCount > 0 else { return }
        for ticket in tickets {
            seen.formUnion(ticket.teamReplies.map(\.id))
        }
        saveSeen()
    }

    // MARK: Server

    /// Calls one of the feedback functions as the account, with this
    /// device's reply key (for anything sent while signed out).
    private func call(_ function: String, _ arguments: [String: Any]) async throws -> Data {
        guard let auth, let client = auth.client else { throw FeedbackTicketError.notConnected }
        var token: String?
        if auth.isSignedIn { token = try? await auth.accessToken() }
        var payload = arguments
        if let key = defaults.string(forKey: Keys.replyKey).flatMap(UUID.init(uuidString:)) {
            payload["p_reply_key"] = key.uuidString.lowercased()
        } else {
            payload["p_reply_key"] = NSNull()
        }
        let body = try JSONSerialization.data(withJSONObject: payload)
        do {
            return try await client.send("POST", path: "rest/v1/rpc/\(function)", body: body, accessToken: token)
        } catch SupabaseError.http(_, let message) {
            throw FeedbackTicketError(serverMessage: message)
        } catch is URLError {
            throw FeedbackTicketError.notConnected
        }
    }

    private func update(_ ticket: FeedbackTicket) {
        var next = tickets
        if let index = next.firstIndex(where: { $0.id == ticket.id }) {
            next[index] = ticket
        } else {
            next.append(ticket)
        }
        apply(next)
    }

    private func apply(_ fresh: [FeedbackTicket]) {
        tickets = FeedbackReplyRules.sorted(fresh)
        if let data = try? JSONEncoder().encode(tickets) { defaults.set(data, forKey: Keys.cache) }
        // Forget ids that are gone (a deleted ticket, another account's).
        var ids = Set<UUID>()
        for ticket in tickets {
            ids.formUnion(ticket.messages.map(\.id))
        }
        seen.formIntersection(ids)
        saveSeen()
    }

    private func saveSeen() {
        defaults.set(seen.map(\.uuidString), forKey: Keys.seen)
    }

    /// A my_feedback_tickets() row.
    private struct Row: Decodable {
        let feedback_id: UUID
        let category: String?
        let feedback: String?
        let sent_at: String
        let status: String?
        let messages: [MessageRow]?

        var value: FeedbackTicket? {
            guard let sentAt = Timestamp.date(from: sent_at) else { return nil }
            let status = status.flatMap(FeedbackTicketStatus.init(rawValue:)) ?? .open
            let messages = (messages ?? []).compactMap { $0.value }
            return FeedbackTicket(id: feedback_id, category: category, message: feedback ?? "", sentAt: sentAt, status: status, messages: messages)
        }
    }

    /// One entry of a row's `messages`.
    private struct MessageRow: Decodable {
        let id: UUID
        let at: String
        let message: String
        let fromSender: Bool?

        var value: FeedbackMessage? {
            guard let date = Timestamp.date(from: at) else { return nil }
            return FeedbackMessage(id: id, at: date, text: message, fromSender: fromSender ?? false)
        }
    }
}
