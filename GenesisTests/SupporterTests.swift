import CoreGraphics
import Foundation
import Testing
import UIKit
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

    @Test func aFounderWhoTippedHoldsBothSeals() {
        let both = SupporterLevel.held(productIDs: [SupportProduct.founder.rawValue, SupportProduct.tipSmall.rawValue, "other"])
        let tips = SupporterLevel.held(productIDs: [SupportProduct.tipSmall.rawValue, SupportProduct.tipLarge.rawValue])
        let none = SupporterLevel.held(productIDs: [String]())
        #expect(both == [.founder, .supporter])
        #expect(tips == [.supporter])
        #expect(none.isEmpty)
    }

    /// Both seals show until one is chosen, gold first; a choice only
    /// matters with both held, and never shows a seal not held.
    @Test func theChosenSealShows() {
        let both: Set<SupporterLevel> = [.founder, .supporter]
        let unchosen = SealChoice.seals(held: both, choice: nil)
        let gold = SealChoice.seals(held: both, choice: .founder)
        let copper = SealChoice.seals(held: both, choice: .supporter)
        let all = SealChoice.seals(held: both, choice: .both)
        let onlyGold = SealChoice.seals(held: [.founder], choice: .supporter)
        let onlyCopper = SealChoice.seals(held: [.supporter], choice: .founder)
        let nothing = SealChoice.seals(held: [], choice: .both)
        #expect(unchosen == [.founder, .supporter])
        #expect(gold == [.founder])
        #expect(copper == [.supporter])
        #expect(all == [.founder, .supporter])
        #expect(onlyGold == [.founder])
        #expect(onlyCopper == [.supporter])
        #expect(nothing.isEmpty)
    }

    @Test func choosingASealIsRemembered() async throws {
        let defaults = UserDefaults(suiteName: "SupporterTests-\(UUID())")!
        let supporters = SupporterService(backend: nil, defaults: defaults, overridden: true, override: .founder, overrideAlsoTipped: true)
        let canChoose = supporters.canChooseSeal
        let before = supporters.shownSeals
        #expect(canChoose)
        #expect(before == [.founder, .supporter])
        try await supporters.chooseSeal(.supporter)
        let after = supporters.shownSeals
        #expect(after == [.supporter])
        let again = SupporterService(backend: nil, defaults: defaults, overridden: true, override: .founder, overrideAlsoTipped: true)
        let remembered = again.shownSeals
        #expect(remembered == [.supporter])
        let founderOnly = SupporterService(backend: nil, defaults: UserDefaults(suiteName: "SupporterTests-\(UUID())")!, overridden: true, override: .founder)
        let single = founderOnly.canChooseSeal
        #expect(!single)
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

    static let duoOpen = CGSize(width: 1426, height: 1003)
    static let phoneSideways = CGSize(width: 844, height: 390)

    static func book(_ size: CGSize, openBook: Bool = true) -> LeatherBound.Book {
        LeatherBound.book(in: size, safeTop: 47, safeBottom: 34, openBook: openBook)
    }

    @Test func thePaperHoldsTheRunningHeadAndPageNumber() {
        for size in [Self.phone, Self.iPad, Self.iPadSideways, Self.duoOpen] {
            let paper = Self.book(size).paper
            #expect(paper.minY <= 47 + 5, "\(size)")
            #expect(paper.maxY >= size.height - 34, "\(size)")
        }
    }

    @Test func tallAreasShowTheForeEdgeOnTheRight() {
        for size in [Self.phone, Self.iPad] {
            let book = Self.book(size)
            let paper = book.paper
            let pageRight = book.picture.x(of: LeatherBound.Art.tall.page.right) ?? 0
            #expect(paper.minX == 0, "\(size)")
            #expect(abs(paper.maxX - (size.width - LeatherBound.foreEdge)) < 0.5, "\(size)")
            #expect(abs(pageRight - paper.maxX) < 0.5, "\(size)")
            #expect(book.headTop == nil && book.footLimit == nil, "\(size)")
        }
    }

    @Test func theSlicesFillTheAreaWithoutGaps() {
        for size in [Self.phone, Self.iPad, Self.iPadSideways, Self.duoOpen, Self.phoneSideways] {
            for openBook in [true, false] {
                let slices = Self.book(size, openBook: openBook).picture.slices
                let first = slices.first?.x.lowerBound ?? 1
                #expect(first <= 0, "\(size)")
                for (one, next) in zip(slices, slices.dropFirst()) {
                    #expect(abs(one.x.upperBound - next.x.lowerBound) < 0.001, "\(size)")
                }
                let last = slices.last?.x.upperBound ?? 0
                #expect(last >= size.width - 0.5, "\(size)")
            }
        }
    }

    @Test func wideAreasShowTheGiltOnBothSides() {
        for size in [Self.iPadSideways, Self.duoOpen, Self.phoneSideways] {
            for openBook in [true, false] {
                let book = Self.book(size, openBook: openBook)
                let paper = book.paper
                // The gilt and a strip of leather show past the paper on
                // both sides, as far on each.
                #expect(paper.minX > 8, "\(size)")
                #expect(abs(paper.minX - (size.width - paper.maxX)) < 0.5, "\(size)")
                // The words keep off the printed rules.
                #expect(book.outerRoom > LeatherBound.foreEdgeGap, "\(size)")
            }
        }
    }

    /// The open book's plain paper is drawn narrower, never cut, so its
    /// curving page edges and rules run on without a break; and its pages
    /// of text are the one sheet on top, in from the stacked gilt edges.
    @Test func wideBookHasNoBreaksAndTurnsOneSheet() {
        for size in [Self.iPadSideways, Self.duoOpen, Self.phoneSideways] {
            for openBook in [true, false] {
                let book = Self.book(size, openBook: openBook)
                let plain = book.picture.slices.filter { !$0.isMirrored }
                for (one, next) in zip(plain, plain.dropFirst()) where one.x.upperBound <= next.x.lowerBound + 0.5 {
                    #expect(abs(one.to - next.from) < 0.0005, "\(size)")
                }
                let edge = book.picture.x(of: LeatherBound.wideSheetEdge) ?? 0
                #expect(book.paper.minX >= edge, "\(size)")
                #expect(book.paper.maxY <= book.picture.y + book.picture.height * LeatherBound.wideSheetFoot + 0.5, "\(size)")
            }
        }
    }

    @Test func onlyTheOpenBookHasAGutter() {
        let open = Self.book(Self.duoOpen)
        let single = Self.book(Self.duoOpen, openBook: false)
        #expect(open.gutterRoom > LeatherBound.foreEdgeGap)
        #expect(single.gutterRoom == 0)
        // One page is the left page and its mirror image.
        let mirrored = single.picture.slices.filter(\.isMirrored).count
        let plain = single.picture.slices.count - mirrored
        let openMirrored = open.picture.slices.filter(\.isMirrored).count
        #expect(mirrored == plain)
        #expect(openMirrored == 0)
    }

    @Test func theRunningHeadAndPageNumberStayOffTheBooksRules() {
        for (safeTop, safeBottom) in [(CGFloat(24), CGFloat(20)), (0, 0)] {
            let book = LeatherBound.book(in: Self.iPadSideways, safeTop: safeTop, safeBottom: safeBottom, openBook: true)
            let ruleBottom = book.picture.y + book.picture.height * LeatherBound.wideHeadRuleBottom
            let footRule = book.picture.y + book.picture.height * LeatherBound.wideFootRuleTop
            #expect((book.headTop ?? 0) > ruleBottom)
            #expect((book.footLimit ?? .infinity) < footRule)
            #expect((book.headTop ?? 0) > book.paper.minY)
            #expect((book.footLimit ?? .infinity) < book.paper.maxY)
        }
    }

    @Test func pagesAreLaidOutOnThePaperOnly() {
        let style = ReaderStyle(preferences: ReaderPreferences(), theme: .leather, contentSizeCategory: .large)
        let outer = ReaderLayout(size: Self.duoOpen, safeArea: UIEdgeInsets(top: 47, left: 0, bottom: 34, right: 0), style: style, margins: .regular)
        let book = Self.book(Self.duoOpen)
        let inner = outer.insideBook(book)
        #expect(inner.size == book.paper.size)
        #expect(inner.safeArea.top == 0)
        // Each page of the spread keeps the same width of text, off the
        // rules outside and the gutter inside.
        let left = inner.spreadPage(left: true)
        let right = inner.spreadPage(left: false)
        #expect(left.textInsets.left >= book.outerRoom)
        #expect(left.textInsets.right >= book.gutterRoom)
        #expect(right.textInsets.left >= book.gutterRoom)
        #expect(left.pageTextSize.width == right.pageTextSize.width)
        // The running head sits under the rules, on the paper.
        let headTop = (book.headTop ?? 0) - book.paper.minY
        #expect(left.headerY >= headTop)
    }

    /// A page curl's moving scene is asked once with no width before it's
    /// laid out: no slices, never a crash.
    @Test func noRoomDrawsNothing() {
        #expect(LeatherBound.strip(lead: 0.1...0.3, flex: 0.3...0.62, tail: 0.62...1, x: 0, width: -29.9, unit: 0.74).isEmpty)
        #expect(LeatherBound.strip(lead: 0.1...0.3, flex: 0.3...0.62, tail: 0.62...1, x: 0, width: 100, unit: 0).isEmpty)
        for size in [CGSize(width: 0, height: 1), CGSize(width: 0, height: 0), CGSize(width: 10, height: 400), CGSize(width: 400, height: 0)] {
            for openBook in [true, false] {
                let book = LeatherBound.book(in: size, safeTop: 47, safeBottom: 34, openBook: openBook)
                let bad = book.picture.slices.filter { $0.x.upperBound < $0.x.lowerBound }
                #expect(bad.isEmpty)
            }
        }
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
            #expect(warmth >= 0.85 && warmth <= 1.0)
        }
    }

    @Test func motesStayFaintAndOnScreen() {
        for mote in LeatherBound.motes {
            for step in 0..<40 {
                let placed = LeatherBound.mote(mote, at: Double(step) * 1.3, in: Self.phone)
                let opacity = placed.opacity
                let y = placed.point.y
                #expect(opacity <= 0.32)
                #expect(y >= 0 && y <= Self.phone.height)
            }
        }
    }
}
