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
    static let phoneSideways = CGSize(width: 844, height: 390)
    static let iPad = CGSize(width: 1024, height: 1366)
    static let iPadSideways = CGSize(width: 1366, height: 1024)
    static let iPad11 = CGSize(width: 834, height: 1194)
    static let iPad11Sideways = CGSize(width: 1194, height: 834)
    static let duoFolded = CGSize(width: 466, height: 678)
    static let duoOpen = CGSize(width: 951, height: 669)

    @Test func eachShapeGetsItsOwnPicture() {
        let phone = LeatherBound.art(for: Self.phone)
        let phoneSideways = LeatherBound.art(for: Self.phoneSideways)
        let pads = [Self.iPad, Self.iPad11, Self.duoFolded].map { LeatherBound.art(for: $0) }
        let padsSideways = [Self.iPadSideways, Self.iPad11Sideways, Self.duoOpen].map { LeatherBound.art(for: $0) }
        #expect(phone == .tall)
        #expect(phoneSideways == .wide)
        #expect(pads == [.padTall, .padTall, .padTall])
        #expect(padsSideways == [.padWide, .padWide, .padWide])
    }

    @Test func thePhonePageHoldsTheRunningHeadAndPageNumber() {
        for size in [Self.phone, Self.phoneSideways] {
            let page = LeatherBound.pageFrame(in: size, safeTop: 47, safeBottom: 34)
            let top = page.minY
            let bottom = page.maxY
            #expect(top <= 47 + 5, "\(size)")
            #expect(bottom >= size.height - 34, "\(size)")
        }
    }

    @Test func theIPadPicturesCoverTheAreaAndShowTheWholeBook() {
        for size in [Self.iPad, Self.iPad11, Self.duoFolded, Self.iPadSideways, Self.iPad11Sideways, Self.duoOpen] {
            let art = LeatherBound.artFrame(in: size, safeTop: 24, safeBottom: 20)
            let page = LeatherBound.pageFrame(in: size, safeTop: 24, safeBottom: 20)
            let covers = art.minX <= 0.5 && art.minY <= 0.5 && art.maxX >= size.width - 0.5 && art.maxY >= size.height - 0.5
            // Little is cropped: under a tenth of the picture's width or height.
            let cropped = max((art.width - size.width) / art.width, (art.height - size.height) / art.height)
            // The page's foot and its fore-edge side (and both sides of the
            // open book) are on screen, with leather beyond.
            let pageInside = page.maxY < size.height && page.maxX < size.width
            #expect(covers, "\(size)")
            #expect(cropped < 0.1, "\(size)")
            #expect(pageInside, "\(size)")
            if LeatherBound.art(for: size) == .padWide {
                let left = page.minX
                #expect(left > 0, "\(size)")
            }
        }
    }

    @Test func tallAreasKeepTheWordsOffTheForeEdge() {
        let phoneRoom = LeatherBound.rightRoom(in: Self.phone)
        let phonePage = LeatherBound.pageFrame(in: Self.phone, safeTop: 47, safeBottom: 34)
        #expect(abs(phonePage.maxX - (Self.phone.width - LeatherBound.foreEdge)) < 0.5)
        #expect(phoneRoom > LeatherBound.foreEdge)
        for size in [Self.phone, Self.iPad, Self.iPad11, Self.duoFolded] {
            let page = LeatherBound.pageFrame(in: size, safeTop: 47, safeBottom: 34)
            let room = LeatherBound.textRoom(in: size, columns: 0...size.width, safeTop: 47, safeBottom: 34)
            let left = page.minX
            #expect(left <= 0, "\(size)")
            #expect(size.width - room.right < page.maxX, "\(size)")
        }
    }

    @Test func theIPadOpenBooksWordsStayInsideItsFrameAndOffTheGutter() {
        for size in [Self.iPadSideways, Self.iPad11Sideways, Self.duoOpen] {
            let art = LeatherBound.artFrame(in: size, safeTop: 24, safeBottom: 20)
            let frameLeft = art.minX + art.width * LeatherBound.padWideFrameInset
            let frameRight = art.maxX - art.width * LeatherBound.padWideFrameInset
            let half = (size.width / 2).rounded(.down)
            let leftPage = LeatherBound.textRoom(in: size, columns: 0...half, safeTop: 24, safeBottom: 20)
            let rightPage = LeatherBound.textRoom(in: size, columns: (size.width - half)...size.width, safeTop: 24, safeBottom: 20)
            let whole = LeatherBound.textRoom(in: size, columns: 0...size.width, safeTop: 24, safeBottom: 20)
            let gutterLeft = art.midX - art.width * LeatherBound.padWideGutterHalf
            #expect(leftPage.left > frameLeft, "\(size)")
            #expect(size.width - whole.right < frameRight, "\(size)")
            #expect(half - leftPage.right < gutterLeft, "\(size)")
            // The two pages of a spread hold the same width of text.
            #expect(leftPage.left == rightPage.right, "\(size)")
            #expect(leftPage.right == rightPage.left, "\(size)")
        }
    }

    @Test func oneWidePageShowsOnePageNotTheOpenBook() {
        for size in [Self.phoneSideways, Self.iPadSideways, Self.iPad11Sideways, Self.duoOpen] {
            let art = LeatherBound.art(for: size, openBook: false)
            let frame = LeatherBound.artFrame(in: size, safeTop: 24, safeBottom: 20, openBook: false)
            let page = LeatherBound.pageFrame(in: size, safeTop: 24, safeBottom: 20, openBook: false)
            let room = LeatherBound.textRoom(in: size, columns: 0...size.width, safeTop: 24, safeBottom: 20, openBook: false)
            let head = LeatherBound.headTop(in: size, safeTop: 24, safeBottom: 20, openBook: false)
            let covers = frame.minX <= 0.5 && frame.minY <= 0.5 && frame.maxX >= size.width - 0.5 && frame.maxY >= size.height - 0.5
            #expect(art == .single, "\(size)")
            #expect(covers, "\(size)")
            // The words stay on the page, which runs top to bottom.
            #expect(room.left > page.minX, "\(size)")
            #expect(size.width - room.right < page.maxX, "\(size)")
            #expect(page.minY <= 0 && page.maxY >= size.height, "\(size)")
            #expect(head == nil, "\(size)")
        }
        // Upright areas keep their page either way.
        let phone = LeatherBound.art(for: Self.phone, openBook: false)
        let iPad = LeatherBound.art(for: Self.iPad, openBook: false)
        #expect(phone == .tall)
        #expect(iPad == .padTall)
    }

    @Test func wideAreasCoverTheWidth() {
        let art = LeatherBound.artFrame(in: Self.phoneSideways, safeTop: 0, safeBottom: 21)
        let left = art.minX
        let right = art.maxX
        let centre = art.midX
        #expect(left <= 0)
        #expect(right >= Self.phoneSideways.width)
        #expect(abs(centre - Self.phoneSideways.width / 2) < 0.5)
    }

    @Test func theRunningHeadAndPageNumberStayOffTheBooksRules() {
        for (safeTop, safeBottom) in [(CGFloat(24), CGFloat(20)), (0, 0)] {
            for size in [Self.phoneSideways, Self.iPadSideways, Self.duoOpen] {
                let art = LeatherBound.artFrame(in: size, safeTop: safeTop, safeBottom: safeBottom)
                let pad = LeatherBound.art(for: size) == .padWide
                let ruleBottom = art.minY + art.height * (pad ? LeatherBound.padWideHeadRuleBottom : LeatherBound.wideHeadRuleBottom)
                let footRule = art.minY + art.height * (pad ? LeatherBound.padWideFootRuleTop : LeatherBound.wideFootRuleTop)
                let head = LeatherBound.headTop(in: size, safeTop: safeTop, safeBottom: safeBottom) ?? 0
                let foot = LeatherBound.footLimit(in: size, safeTop: safeTop, safeBottom: safeBottom) ?? .infinity
                #expect(head > ruleBottom, "\(size)")
                #expect(foot < footRule, "\(size)")
            }
        }
        for size in [Self.iPad, Self.duoFolded] {
            let page = LeatherBound.pageFrame(in: size, safeTop: 24, safeBottom: 20)
            let head = LeatherBound.headTop(in: size, safeTop: 24, safeBottom: 20) ?? 0
            let foot = LeatherBound.footLimit(in: size, safeTop: 24, safeBottom: 20) ?? .infinity
            #expect(head > page.minY, "\(size)")
            #expect(foot < page.maxY, "\(size)")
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
