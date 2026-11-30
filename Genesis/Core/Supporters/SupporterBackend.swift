import Foundation

/// The server side of supporting Versely (migration 20261202000000 and the
/// supporter-sync Edge Function). Nil in UI tests: no network.
protocol SupporterBackend: Sendable {
    /// Sends this Apple Account's signed support transactions; the account's
    /// seal, or nil when it couldn't be reached.
    func sync(signedTransactions: [String], accessToken: String) async -> SupporterSyncReply?
    /// The account's seal and choices (public.my_supporter()).
    func mine(accessToken: String) async throws -> (level: SupporterLevel?, choices: SupporterChoices)
    func setChoices(showInGroups: Bool, thankYou: Bool, thankYouName: String?, accessToken: String) async throws
    /// Every seal the account holds and which it chose to show
    /// (public.my_supporter_seals()).
    func heldSeals(accessToken: String) async throws -> (held: Set<SupporterLevel>, choice: SealChoice?)
    /// Saves which seal the account shows (public.set_supporter_seal).
    func setSealChoice(_ choice: SealChoice, accessToken: String) async throws
    /// Seals of a group's members who chose to show theirs there, gold first.
    func seals(in group: UUID, accessToken: String) async throws -> [UUID: [SupporterLevel]]
    /// The Founders' Thank You list (anyone may read it).
    func thankYou(accessToken: String?) async throws -> [FounderName]
}

struct SupporterSyncReply: Equatable, Sendable {
    let level: SupporterLevel?
}

struct SupabaseSupporterBackend: SupporterBackend {
    let client: SupabaseClient

    private struct SyncBody: Encodable {
        let signedTransactions: [String]
    }

    private struct SyncAnswer: Decodable {
        let level: String?
    }

    func sync(signedTransactions: [String], accessToken: String) async -> SupporterSyncReply? {
        guard let body = try? JSONEncoder().encode(SyncBody(signedTransactions: signedTransactions)),
              let response = try? await client.callFunction("supporter-sync", body: body, accessToken: accessToken),
              response.status == 200,
              let answer = try? JSONDecoder().decode(SyncAnswer.self, from: response.data) else { return nil }
        return SupporterSyncReply(level: answer.level.flatMap(SupporterLevel.init(rawValue:)))
    }

    private struct MineRow: Decodable {
        let level: String?
        let supporter_since: String?
        let founder_since: String?
        let show_in_groups: Bool?
        let thank_you: Bool?
        let thank_you_name: String?
    }

    func mine(accessToken: String) async throws -> (level: SupporterLevel?, choices: SupporterChoices) {
        let data = try await client.send("POST", path: "rest/v1/rpc/my_supporter", body: Data("{}".utf8), accessToken: accessToken)
        guard let row = try JSONDecoder().decode([MineRow].self, from: data).first else { return (nil, SupporterChoices()) }
        let choices = SupporterChoices(
            showInGroups: row.show_in_groups ?? false,
            thankYou: row.thank_you ?? false,
            thankYouName: row.thank_you_name,
            supporterSince: row.supporter_since.flatMap(Self.date),
            founderSince: row.founder_since.flatMap(Self.date)
        )
        return (row.level.flatMap(SupporterLevel.init(rawValue:)), choices)
    }

    private struct ChoicesBody: Encodable {
        let p_show_in_groups: Bool
        let p_thank_you: Bool
        let p_thank_you_name: String?
    }

    func setChoices(showInGroups: Bool, thankYou: Bool, thankYouName: String?, accessToken: String) async throws {
        let body = try JSONEncoder().encode(ChoicesBody(p_show_in_groups: showInGroups, p_thank_you: thankYou, p_thank_you_name: thankYouName))
        _ = try await client.send("POST", path: "rest/v1/rpc/set_supporter_preferences", body: body, accessToken: accessToken)
    }

    private struct HeldRow: Decodable {
        let founder: Bool?
        let supporter: Bool?
        let shown_seal: String?
    }

    func heldSeals(accessToken: String) async throws -> (held: Set<SupporterLevel>, choice: SealChoice?) {
        let data = try await client.send("POST", path: "rest/v1/rpc/my_supporter_seals", body: Data("{}".utf8), accessToken: accessToken)
        guard let row = try JSONDecoder().decode([HeldRow].self, from: data).first else { return ([], nil) }
        var held: Set<SupporterLevel> = []
        if row.founder == true { held.insert(.founder) }
        if row.supporter == true { held.insert(.supporter) }
        return (held, row.shown_seal.flatMap(SealChoice.init(rawValue:)))
    }

    private struct SealChoiceBody: Encodable {
        let p_seal: String
    }

    func setSealChoice(_ choice: SealChoice, accessToken: String) async throws {
        let body = try JSONEncoder().encode(SealChoiceBody(p_seal: choice.rawValue))
        _ = try await client.send("POST", path: "rest/v1/rpc/set_supporter_seal", body: body, accessToken: accessToken)
    }

    private struct SealRow: Decodable {
        let user_id: UUID
        let level: String?
    }

    func seals(in group: UUID, accessToken: String) async throws -> [UUID: [SupporterLevel]] {
        let body = Data(#"{"p_group":"\#(group.uuidString.lowercased())"}"#.utf8)
        let data = try await client.send("POST", path: "rest/v1/rpc/group_member_seals", body: body, accessToken: accessToken)
        var held: [UUID: Set<SupporterLevel>] = [:]
        for row in try JSONDecoder().decode([SealRow].self, from: data) {
            if let level = row.level.flatMap(SupporterLevel.init(rawValue:)) { held[row.user_id, default: []].insert(level) }
        }
        // One row per seal shown (two for a member showing both): gold first.
        return held.mapValues { SealChoice.seals(held: $0, choice: .both) }
    }

    private struct NameRow: Decodable {
        let name: String?
        let founder_since: String?
    }

    func thankYou(accessToken: String?) async throws -> [FounderName] {
        let data = try await client.send("POST", path: "rest/v1/rpc/founders_thank_you", body: Data("{}".utf8), accessToken: accessToken)
        return try JSONDecoder().decode([NameRow].self, from: data).compactMap { row in
            row.name.map { FounderName(name: $0, since: row.founder_since.flatMap(Self.date)) }
        }
    }

    private static func date(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)
    }
}
