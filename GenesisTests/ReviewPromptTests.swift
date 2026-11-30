import Foundation
import Testing
@testable import Genesis

/// The rating prompt's rule against the cases Android tests too
/// (supabase/functions/_shared/fixtures/review_prompt.json, ReviewPromptRuleTest.kt).
@Suite("Review prompt")
struct ReviewPromptTests {
    private static func fixture() throws -> [String: Any] {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("supabase/functions/_shared/fixtures/review_prompt.json")
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
        return object as? [String: Any] ?? [:]
    }

    @Test func sharedCases() throws {
        let cases = try Self.fixture()["cases"] as? [[String: Any]] ?? []
        #expect(cases.count >= 5)
        for item in cases {
            let name = item["name"] as? String ?? ""
            let asks = ReviewPromptRule.shouldAsk(
                version: item["version"] as? String ?? "",
                lastAskedVersion: item["lastAskedVersion"] as? String,
                daysInUse: (item["daysInUse"] as? NSNumber)?.intValue ?? 0,
                readingDays: (item["readingDays"] as? NSNumber)?.intValue ?? 0,
                lastAskedDaysAgo: (item["lastAskedDaysAgo"] as? NSNumber)?.intValue
            )
            let expected = (item["ask"] as? Bool) ?? false
            #expect(asks == expected, "\(name)")
        }
    }

    @Test func sharedNumbers() throws {
        let rules = try Self.fixture()["rules"] as? [String: Any] ?? [:]
        #expect((rules["minimumDaysInUse"] as? NSNumber)?.intValue == ReviewPromptRule.minimumDaysInUse)
        #expect((rules["minimumReadingDays"] as? NSNumber)?.intValue == ReviewPromptRule.minimumReadingDays)
        #expect((rules["daysBetweenAsks"] as? NSNumber)?.intValue == ReviewPromptRule.daysBetweenAsks)
    }

    @MainActor
    private func prompter(version: String = "1.1") -> (ReviewPrompter, UserDefaults) {
        let defaults = UserDefaults(suiteName: "review.\(UUID().uuidString)")!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        return (ReviewPrompter(isEnabled: true, defaults: defaults, calendar: calendar, version: version), defaults)
    }

    private func date(_ day: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        return calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: 12))!
    }

    @MainActor
    @Test func asksOncePerVersionOnThisDevice() {
        let (prompter, defaults) = prompter()
        let days: Set<String> = ["2026-12-01", "2026-12-02", "2026-12-03", "2026-12-05", "2026-12-08"]
        prompter.noteLaunch(now: date(1))
        #expect(!prompter.shouldAsk(readingDays: days, now: date(7)))
        #expect(prompter.shouldAsk(readingDays: days, now: date(8)))
        prompter.didAsk(now: date(8))
        #expect(!prompter.shouldAsk(readingDays: days, now: date(30)))

        // The next version, a month on, may ask once more.
        let next = ReviewPrompter(isEnabled: true, defaults: defaults, calendar: Calendar(identifier: .gregorian), version: "1.2")
        #expect(next.shouldAsk(readingDays: days, now: date(8).addingTimeInterval(31 * 86_400)))
    }

    @MainActor
    @Test func earlierReadingCountsForSomeoneWhoHadVerselyBefore() {
        let (prompter, _) = prompter()
        prompter.noteLaunch(now: date(10))
        let days: Set<String> = ["2026-12-01", "2026-12-02", "2026-12-03", "2026-12-04", "2026-12-10"]
        #expect(prompter.shouldAsk(readingDays: days, now: date(10)))
    }

    @MainActor
    @Test func neverInUITests() {
        let defaults = UserDefaults(suiteName: "review.\(UUID().uuidString)")!
        let prompter = ReviewPrompter(isEnabled: false, defaults: defaults, version: "1.1")
        prompter.goodMoment()
        #expect(prompter.request == nil)
        #expect(!prompter.shouldAsk(readingDays: ["2026-01-01", "2026-01-02", "2026-01-03", "2026-01-04", "2026-01-05"], now: date(1)))
    }

    @MainActor
    @Test func testBuildsNeverUseUpTheAppStoreAsk() {
        let defaults = UserDefaults(suiteName: "review.\(UUID().uuidString)")!
        let days: Set<String> = ["2026-12-01", "2026-12-02", "2026-12-03", "2026-12-05", "2026-12-08"]
        let testFlight = ReviewPrompter(isEnabled: true, defaults: defaults, version: "1.1", build: .test)
        testFlight.noteLaunch(now: date(1))
        testFlight.didAsk(now: date(8))
        #expect(!testFlight.shouldAsk(readingDays: days, now: date(9)))

        // The App Store copy of the same version, installed over it, still asks.
        let appStore = ReviewPrompter(isEnabled: true, defaults: defaults, version: "1.1", build: .appStore)
        #expect(appStore.shouldAsk(readingDays: days, now: date(9)))

        // A reset clears only the test copy's record.
        appStore.didAsk(now: date(9))
        testFlight.resetTestRecord()
        appStore.resetTestRecord()
        #expect(testFlight.shouldAsk(readingDays: days, now: date(9)))
        #expect(!appStore.shouldAsk(readingDays: days, now: date(9)))
    }
}
