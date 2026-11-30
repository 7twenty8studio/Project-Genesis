import StoreKit
import Foundation
import Observation

/// When Versely may show the App Store's rating prompt (VRS-23; pure, shared
/// with Android through fixtures/review_prompt.json). Only Apple's own
/// prompt, never a question of ours first (App Review 5.6.1; Google forbids
/// "review gating"), and only after real use: a week in, five days of reading.
/// Once per app version on this device, at least 30 days apart; a new phone
/// or a reinstall starts fresh. Apple shows it at most 3 times a year anyway.
enum ReviewPromptRule {
    static let minimumDaysInUse = 7
    static let minimumReadingDays = 5
    static let daysBetweenAsks = 30
    /// After the good moment, so its ribbon or banner is seen first.
    static let delay: Duration = .milliseconds(1500)

    static func shouldAsk(
        version: String,
        lastAskedVersion: String?,
        daysInUse: Int,
        readingDays: Int,
        lastAskedDaysAgo: Int?
    ) -> Bool {
        guard lastAskedVersion != version else { return false }
        guard daysInUse >= minimumDaysInUse, readingDays >= minimumReadingDays else { return false }
        if let lastAskedDaysAgo, lastAskedDaysAgo < daysBetweenAsks { return false }
        return true
    }
}

/// What this device remembers about asking (UserDefaults, never synced).
struct ReviewPromptRecord: Codable, Equatable, Sendable {
    var firstSeen: Date?
    var lastAskedAt: Date?
    var lastAskedVersion: String?
}

/// Where this copy of Versely came from. Only App Store copies keep the real
/// record; TestFlight and Xcode copies keep their own, so testing never uses
/// up the App Store's ask (Apple shows nothing in TestFlight, VRS-27).
enum ReviewBuild: Sendable, Equatable {
    case appStore
    case test

    var recordKey: String {
        switch self {
        case .appStore: "review.record"
        case .test: "review.record.test"
        }
    }

    /// Xcode builds are DEBUG; TestFlight's app transaction is from the
    /// sandbox. When StoreKit can't tell, it's treated as the App Store.
    static func detect() async -> ReviewBuild {
        #if DEBUG
        return .test
        #else
        switch try? await AppTransaction.shared {
        case .some(.verified(let transaction)), .some(.unverified(let transaction, _)):
            return transaction.environment == .production ? .appStore : .test
        case .none:
            return .appStore
        }
        #endif
    }

    /// Until `detect()` answers.
    static var assumed: ReviewBuild {
        #if DEBUG
        .test
        #else
        .appStore
        #endif
    }
}

/// Good moments call `goodMoment()`; RootView, which knows what's on screen,
/// shows Apple's prompt when `request` changes and the rule allows it.
/// Settings › Rate Versely counts as an answer for this version.
@MainActor
@Observable
final class ReviewPrompter {
    static let shared = ReviewPrompter()

    /// Set at each good moment; RootView reacts to it.
    private(set) var request: Date?

    @ObservationIgnored let isEnabled: Bool
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored let version: String
    /// Set from `ReviewBuild.detect()` at launch (RootView).
    @ObservationIgnored var build: ReviewBuild
    /// Set by `resetTestRecord()` (test copies only) until the next ask.
    @ObservationIgnored private(set) var skipsRulesOnce = false

    /// The App Store page's "Write a Review" link.
    static let writeReviewURL = URL(string: "https://apps.apple.com/app/id6822881349?action=write-review")!

    init(
        isEnabled: Bool = !ProcessInfo.processInfo.arguments.contains("-uiTesting"),
        defaults: UserDefaults = .standard,
        calendar: Calendar = .current,
        version: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
        build: ReviewBuild = .assumed
    ) {
        self.build = build
        self.isEnabled = isEnabled
        self.defaults = defaults
        self.calendar = calendar
        self.version = version
    }

    var record: ReviewPromptRecord {
        get {
            guard let data = defaults.data(forKey: build.recordKey),
                  let record = try? JSONDecoder().decode(ReviewPromptRecord.self, from: data) else { return ReviewPromptRecord() }
            return record
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) { defaults.set(data, forKey: build.recordKey) }
        }
    }

    /// Remembers the first time Versely ran with this rule (launch).
    func noteLaunch(now: Date = .now) {
        guard record.firstSeen == nil else { return }
        record.firstSeen = now
    }

    /// A chapter or plan day finished, a milestone, a prayer answered.
    func goodMoment(now: Date = .now) {
        guard isEnabled else { return }
        request = now
    }

    /// Whether to show the prompt now, given the reading days kept by
    /// `ReadingProgress` ("yyyy-MM-dd").
    func shouldAsk(readingDays: Set<String>, now: Date = .now) -> Bool {
        guard isEnabled, !version.isEmpty else { return false }
        // After a reset in a test copy, the next good moment asks whatever
        // the day rules say, so it can be tried at once.
        if build == .test, skipsRulesOnce { return true }
        let current = record
        let firstReading = readingDays.min().flatMap { Timestamp.day(from: $0, calendar: calendar) }
        let start = [current.firstSeen, firstReading].compactMap { $0 }.min() ?? now
        return ReviewPromptRule.shouldAsk(
            version: version,
            lastAskedVersion: current.lastAskedVersion,
            daysInUse: days(from: start, to: now),
            readingDays: readingDays.count,
            lastAskedDaysAgo: current.lastAskedAt.map { days(from: $0, to: now) }
        )
    }

    /// The prompt was shown, or the person rated from Settings.
    func didAsk(now: Date = .now) {
        var current = record
        current.lastAskedAt = now
        current.lastAskedVersion = version
        record = current
        skipsRulesOnce = false
        request = nil
    }

    /// Settings › Developer: forget this copy's asks (test copies only).
    func resetTestRecord() {
        guard build == .test else { return }
        defaults.removeObject(forKey: build.recordKey)
        skipsRulesOnce = true
        request = nil
    }

    private func days(from start: Date, to end: Date) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: end)).day ?? 0
    }
}
