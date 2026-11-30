import CoreGraphics
import Foundation
import Testing
@testable import Genesis

/// VRS-26: the Founder's pass, tips and seals, and Leather Bound.
@MainActor
@Suite("Supporters and Leather Bound")
struct SupporterTests {
    private func service(premium: Bool) -> EntitlementService {
        EntitlementService(defaults: UserDefaults(suiteName: "SupporterTests-\(UUID())")!, override: premium)
    }

    // MARK: Seals

    @Test func thePassMakesAFounderAndATipASupporter() {
        let none = SupporterLevel.from(productIDs: [String]())
        let tip = SupporterLevel.from(productIDs: [SupportProduct.tipSmall.rawValue])
        let both = SupporterLevel.from(productIDs: [SupportProduct.tipLarge.rawValue, SupportProduct.founder.rawValue])
        let other = SupporterLevel.from(productIDs: ["com.7twenty8studio.versely.premium.monthly"])
        #expect(none == nil)
        #expect(tip == .supporter)
        #expect(both == .founder)
        #expect(other == nil)
    }

    @Test func theHigherSealWins() {
        let store = SupporterLevel.best(.supporter, .founder)
        let account = SupporterLevel.best(.founder, nil)
        let onlyAccount = SupporterLevel.best(nil, .supporter)
        let neither = SupporterLevel.best(nil, nil)
        #expect(store == .founder)
        #expect(account == .founder)
        #expect(onlyAccount == .supporter)
        #expect(neither == nil)
    }

    @Test func productsMatchTheServer() {
        // supabase/functions/_shared/supporters.ts and the migration list these.
        let ids = SupportProduct.ids
        #expect(ids == [
            "com.7twenty8studio.versely.founder",
            "com.7twenty8studio.versely.tip.small",
            "com.7twenty8studio.versely.tip.medium",
            "com.7twenty8studio.versely.tip.large",
        ])
        let tips = SupportProduct.tips.count
        #expect(tips == 3)
    }

    @Test func thankYouNames() {
        let suggested = ThankYouName.suggestion(from: "Maria Gonzalez Lopez")
        let single = ThankYouName.suggestion(from: "Jeo")
        let empty = ThankYouName.suggestion(from: nil)
        let blank = ThankYouName.cleaned("   ")
        let trimmed = ThankYouName.cleaned("  Ana P. ")
        let long = ThankYouName.cleaned(String(repeating: "a", count: 60))
        #expect(suggested == "Maria L.")
        #expect(single == "Jeo")
        #expect(empty == "")
        #expect(blank == nil)
        #expect(trimmed == "Ana P.")
        #expect(long?.count == ThankYouName.maxLength)
    }

    @Test func syncOnlyWhenSomethingChanged() {
        let account = UUID()
        let ids = ["2", "1"]
        let fingerprint = SupporterSyncPolicy.fingerprint(account: account, transactionIDs: ["1", "2"])
        let first = SupporterSyncPolicy.shouldSync(account: account, transactionIDs: ids, last: nil, force: false)
        let same = SupporterSyncPolicy.shouldSync(account: account, transactionIDs: ids, last: fingerprint, force: false)
        let forced = SupporterSyncPolicy.shouldSync(account: account, transactionIDs: ids, last: fingerprint, force: true)
        let newTip = SupporterSyncPolicy.shouldSync(account: account, transactionIDs: ids + ["3"], last: fingerprint, force: false)
        let signedOut = SupporterSyncPolicy.shouldSync(account: nil, transactionIDs: ids, last: nil, force: true)
        let nothing = SupporterSyncPolicy.shouldSync(account: account, transactionIDs: [], last: nil, force: true)
        #expect(first)
        #expect(!same)
        #expect(forced)
        #expect(newTip)
        #expect(!signedOut)
        #expect(!nothing)
    }

    // MARK: Leather Bound is the Founders' own

    @Test func leatherBoundIsForFoundersOnly() {
        let free = service(premium: false)
        let premium = service(premium: true)
        let founder = service(premium: false)
        founder.setFounder(true)
        let freeAllows = free.allows(ReaderTheme.leather)
        let premiumAllows = premium.allows(ReaderTheme.leather)
        let founderAllows = founder.allows(ReaderTheme.leather)
        let founderForest = founder.allows(ReaderTheme.forest)
        #expect(!freeAllows)
        #expect(!premiumAllows)
        #expect(founderAllows)
        #expect(!founderForest)
        let isPremium = ReaderTheme.leather.isPremium
        #expect(!isPremium)
    }

    @Test func overriddenServiceTellsTheEntitlements() {
        let entitlements = service(premium: false)
        let supporters = SupporterService(backend: nil, defaults: UserDefaults(suiteName: "SupporterTests-\(UUID())")!, overridden: true, override: .founder)
        supporters.onChange = { level in entitlements.setFounder(level == .founder) }
        supporters.start()
        let founder = entitlements.isFounder
        let loaded = supporters.hasLoaded
        #expect(founder)
        #expect(loaded)
    }

    @Test func leatherBoundIsALightPage() {
        let dark = ReaderTheme.leather.isDark
        let sceneDark = ThemeScene.leather.isDark
        let palette = ReaderTheme.leather.palette
        let paletteDark = palette.isDark
        #expect(!dark)
        #expect(!sceneDark)
        #expect(!paletteDark)
    }

    // MARK: Leather Bound's page

    static let phone = CGSize(width: 390, height: 844)
    static let iPad = CGSize(width: 1024, height: 1366)
    static let iPadSideways = CGSize(width: 1366, height: 1024)

    @Test func thePageHoldsTheRunningHeadAndPageNumber() {
        for size in [Self.phone, Self.iPad, Self.iPadSideways] {
            let page = LeatherBound.pageFrame(in: size, safeTop: 47, safeBottom: 34)
            let top = page.minY
            let bottom = page.maxY
            #expect(top <= 47 + 5, "\(size)")
            #expect(bottom >= size.height - 34, "\(size)")
        }
    }

    @Test func tallAreasShowTheForeEdgeOnTheRight() {
        for size in [Self.phone, Self.iPad] {
            let page = LeatherBound.pageFrame(in: size, safeTop: 47, safeBottom: 34)
            let right = page.maxX
            let left = page.minX
            let room = LeatherBound.rightRoom(in: size)
            #expect(abs(right - (size.width - LeatherBound.foreEdge)) < 0.5, "\(size)")
            #expect(left <= 0, "\(size)")
            #expect(room > LeatherBound.foreEdge, "\(size)")
        }
        let wideRoom = LeatherBound.rightRoom(in: Self.iPadSideways)
        #expect(wideRoom == 0)
    }

    @Test func wideAreasCoverTheWidth() {
        let art = LeatherBound.artFrame(in: Self.iPadSideways, safeTop: 24, safeBottom: 20)
        let left = art.minX
        let right = art.maxX
        let centre = art.midX
        #expect(left <= 0)
        #expect(right >= Self.iPadSideways.width)
        #expect(abs(centre - Self.iPadSideways.width / 2) < 0.5)
    }

    @Test func theRunningHeadAndPageNumberStayOffTheBooksRules() {
        for (safeTop, safeBottom) in [(CGFloat(24), CGFloat(20)), (0, 0)] {
            let art = LeatherBound.artFrame(in: Self.iPadSideways, safeTop: safeTop, safeBottom: safeBottom)
            let ruleBottom = art.minY + art.height * LeatherBound.wideHeadRuleBottom
            let footRule = art.minY + art.height * LeatherBound.wideFootRuleTop
            let head = LeatherBound.headTop(in: Self.iPadSideways, safeTop: safeTop, safeBottom: safeBottom) ?? 0
            let foot = LeatherBound.footLimit(in: Self.iPadSideways, safeTop: safeTop, safeBottom: safeBottom) ?? .infinity
            #expect(head > ruleBottom)
            #expect(foot < footRule)
        }
        let tallHead = LeatherBound.headTop(in: Self.phone, safeTop: 47, safeBottom: 34)
        let tallFoot = LeatherBound.footLimit(in: Self.phone, safeTop: 47, safeBottom: 34)
        #expect(tallHead == nil)
        #expect(tallFoot == nil)
    }

    @Test func theGlintSweepsThenRests() {
        let start = LeatherBound.glint(at: 0)
        let middle = LeatherBound.glint(at: LeatherBound.glintSweep / 2)
        let resting = LeatherBound.glint(at: LeatherBound.glintSweep + 1)
        let next = LeatherBound.glint(at: LeatherBound.glintPeriod + 0.01)
        let restingStrength = LeatherBound.glintStrength(at: LeatherBound.glintSweep + 1)
        #expect(start == 0)
        #expect(abs((middle ?? 0) - 0.5) < 0.01)
        #expect(resting == nil)
        #expect(next != nil)
        #expect(restingStrength == 0)
    }

    @Test func theLightOnlyBreathes() {
        for step in 0..<200 {
            let warmth = LeatherBound.warmth(at: Double(step) * 0.37)
            #expect(warmth >= 0.7 && warmth <= 1.0)
        }
    }

    @Test func motesStayFaintAndOnScreen() {
        for mote in LeatherBound.motes {
            for step in 0..<40 {
                let placed = LeatherBound.mote(mote, at: Double(step) * 1.3, in: Self.phone)
                let opacity = placed.opacity
                let y = placed.point.y
                #expect(opacity <= LeatherBound.maxMoteOpacity)
                #expect(y >= 0 && y <= Self.phone.height)
            }
        }
    }
}
