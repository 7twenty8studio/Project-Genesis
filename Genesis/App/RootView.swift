import Combine
import SwiftData
import SwiftUI

/// Chooses onboarding or the main app, and applies the paper theme everywhere.
struct RootView: View {
    @Environment(ReaderSettings.self) private var settings
    @Environment(BibleLibrary.self) private var library
    @Environment(StudyResourceLibrary.self) private var studyResources
    @Environment(ReadingProgress.self) private var progress
    @Environment(AppRouter.self) private var router
    @Environment(SyncService.self) private var sync
    @Environment(EntitlementService.self) private var entitlements
    @Environment(SupporterService.self) private var supporters
    @Environment(AuthService.self) private var auth
    @Environment(FeatureFlagService.self) private var flags
    @Environment(WhatsNewService.self) private var whatsNew
    @Environment(AudioPlayerService.self) private var audio
    @Environment(AmbientSoundService.self) private var ambient
    @Environment(FeaturePreferences.self) private var features
    @Environment(NotificationPreferences.self) private var notifications
    @Environment(GoalPreferences.self) private var goals
    @Environment(CommunityStore.self) private var community
    @Environment(MorningWelcome.self) private var welcome
    @Environment(ChallengeAutoTick.self) private var challengeAutoTick
    @Environment(FeedbackReplies.self) private var feedbackReplies
    @Environment(\.modelContext) private var modelContext
    @Environment(\.colorScheme) private var colorScheme
    @State private var showsWelcome = false
    /// True once night reading follows the system's Dark Mode.
    @State private var followsSystemAppearance = false
    /// The Prayer Journal switch as last seen, so its reminders pause and resume with it.
    @State private var prayerSwitch: Bool?
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("onboarding.complete") private var onboardingComplete = false

    var body: some View {
        // Night reading may swap the person's theme for Night or Starlight.
        let current = settings.currentTheme(premium: entitlements.allows(.premiumThemes))
        let theme = current.resolved(for: colorScheme)
        Group {
            if onboardingComplete {
                MainTabView()
            } else {
                OnboardingView {
                    // A new install: what shipped with the app isn't news,
                    // and setup was today's welcome.
                    whatsNew.markShippedFeaturesSeen()
                    welcome.markShown()
                    onboardingComplete = true
                }
            }
        }
        // A sermon link (QR code) goes first: What's New waits, and closes if it was showing.
        .whatsNewSheet(isReady: onboardingComplete && scenePhase == .active && !showsWelcome, yields: router.sermonLink != nil || router.pendingSermon != nil)
        // Apple's rating prompt, after a good moment (VRS-23).
        .reviewPrompts(isReady: onboardingComplete && !showsWelcome)
        // Premium: a quiet welcome the first time Versely opens each day.
        .fullScreenCover(isPresented: $showsWelcome) {
            MorningWelcomeView { showsWelcome = false }
        }
        // With the Seasons icon, move the Home Screen icon on with the season.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { AppIcon.apply() }
        }
        .environment(\.palette, theme.palette)
        .tint(theme.palette.accent)
        // Explicit themes pin light or dark chrome; Auto follows the system.
        .preferredColorScheme(current == .automatic ? nil : (theme.isDark ? .dark : .light))
        // Switch to and from the night theme on time.
        .task(id: settings.preferences.nightReading) { await followNightReading() }
        // A sermon from its link or QR code: shown once whatever was on
        // screen has closed (a sheet can't open over another), which also
        // covers a link that launches Versely.
        .task(id: router.pendingSermon) {
            guard router.pendingSermon != nil else { return }
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            router.showPendingSermon()
        }
        .onOpenURL { url in openLink(url) }
        // A sermon's https link (a QR code from the Camera, Safari, Messages)
        // arrives as a Universal Link, which iOS hands over as a web-browsing
        // activity rather than always through onOpenURL; take it here too.
        // Opening the same sermon twice only shows it once.
        .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
            if let url = activity.webpageURL { openLink(url) }
        }
        .task {
            followSystemAppearance()
            // Prayers live only in the Prayer Journal now.
            let bible = library.current
            StudyStore(context: modelContext).movePrayerNotesToJournal { chapter in
                (try? bible.chapter(chapter))?.verses.last?.id.verse
            }
            entitlements.start()
            supporters.start()
            sync.start()
            Task { await flags.refresh() }
            Task { await audio.catalog.refresh() }
            Task { await PushNotifications.shared.refreshRegistration() }
            Task { await feedbackReplies.refresh() }
            Task { await library.refreshCatalog() }
            // Corrected editions of downloaded study packs, on Wi-Fi.
            if studyResources.hasAnyInstalled {
                Task { await studyResources.refreshCatalog() }
            }
            Task { await challengeAutoTick.refresh() }
            refreshWidgets()
            offerWelcome()
        }
        // A hidden Prayer Journal (or prayer reminders switched off in
        // Settings › Notifications) pauses its reminders; on puts them back.
        .onChange(of: features.isOn(.prayer) && notifications.allows(.prayer), initial: true) { _, on in
            PrayerReminders.follow(PrayerReminders.change(wasOn: prayerSwitch, isOn: on), context: modelContext)
            prayerSwitch = on
        }
        // Pushes (group announcements, nudges, replies to feedback) follow
        // Settings › Notifications: the device stays registered while any is wanted.
        .onChange(of: wantsPushes, initial: true) { _, allowed in
            PushNotifications.shared.allowsGroupAnnouncements = allowed
        }
        // Reminders follow their settings straight away.
        .onChange(of: notifications.version) { refreshReminders() }
        // Streak shields (Settings › Goals & Streaks) change the streak, and
        // the daily goal changes today's reading reminder.
        .onChange(of: goals.usesStreakShields && features.isOn(.goals), initial: true) { _, on in
            progress.streakShieldsActive = on
            refreshWidgets()
        }
        .onChange(of: goals.goal) { refreshReminders() }
        // Whether others may nudge you, and whether announcements reach you,
        // follow Settings › Notifications (and the Group Nudges switch); the
        // server keeps the answers, as one device may take one and not the other.
        .task(id: PushChoice(user: auth.user?.id, groups: flags.isOn(.groups), nudges: acceptsNudges, announcements: notifications.allows(.groups))) {
            guard auth.isSignedIn, flags.isOn(.groups) else { return }
            let backend = community.backend
            try? await backend.setAcceptsNudges(acceptsNudges)
            try? await backend.setAcceptsAnnouncements(notifications.allows(.groups))
        }
        // A hidden Memorise leaves its widget showing the off state.
        .onChange(of: features.isOn(.memorise)) { refreshWidgets() }
        // Premium Bibles open only with Premium (once StoreKit has answered,
        // so a subscriber isn't moved off their Bible at launch).
        .onChange(of: premiumBiblesUnlocked, initial: true) { _, unlocked in
            library.premiumBiblesUnlocked = unlocked
        }
        .onChange(of: entitlements.signedTransaction, initial: true) { _, transaction in
            library.premiumProof = PremiumProof(accessToken: library.premiumProof?.accessToken, signedTransaction: transaction)
        }
        .onChange(of: entitlements.isPremium) {
            keepThemeAvailable()
            keepAmbientAvailable()
            refreshWidgets()
        }
        .onChange(of: auth.user?.id) {
            Task { await refreshGrant() }
            // A new account: tell the server about the subscription.
            Task { await entitlements.syncWithServer() }
            // and about the Founder's pass and tips; its own seal.
            Task {
                await supporters.syncWithServer()
                await supporters.refreshAccount(force: true)
            }
            Task { await challengeAutoTick.refresh(force: true) }
            // Another account (or none): its own replies to feedback.
            Task { await feedbackReplies.refresh(force: true) }
        }
        .onChange(of: supporters.hasLoaded) { keepThemeAvailable() }
        .onChange(of: entitlements.hasLoaded) {
            keepThemeAvailable()
            keepAmbientAvailable()
            offerWelcome()
        }
        // Ambient sounds sit quieter while the Bible is read aloud.
        .onChange(of: audio.isPlaying) { _, playing in ambient.setDucked(playing) }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                settings.nightClock = .now
                followSystemAppearance()
                sync.schedule(after: .zero)
                Task { await refreshGrant() }
                // Only when the subscription changed, or once a day.
                Task { await entitlements.syncWithServer() }
                Task { await supporters.refreshAccount() }
                audio.liveActivity.appBecameActive()
                Task { await flags.refresh() }
                Task { await challengeAutoTick.refresh() }
                Task { await feedbackReplies.refresh() }
                refreshWidgets()
                offerWelcome()
            case .background:
                refreshWidgets()
                // A welcome that couldn't be shown (another sheet was up) is
                // offered again next time, and What's New isn't held back.
                showsWelcome = false
            default:
                break
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .genesisUserDataDidChange)) { _ in refreshWidgets() }
        .onReceive(NotificationCenter.default.publisher(for: .genesisDidSync)) { _ in refreshWidgets() }
        .onChange(of: library.editionVersion) { router.reader.translationEditionChanged() }
        // Premium widgets follow the reading theme.
        .onChange(of: settings.preferences.theme) { refreshWidgets() }
        .onChange(of: library.currentTranslation) {
            refreshWidgets()
            // Keep listening in the new translation.
            audio.settingsChanged()
        }
    }

    /// The morning welcome, once a day, once Premium is known and the app is
    /// in front. The view marks the day as greeted when it actually appears.
    private func offerWelcome() {
        guard onboardingComplete, scenePhase == .active, entitlements.hasLoaded, !showsWelcome,
              welcome.shouldShow(isPremium: entitlements.isPremium) else { return }
        showsWelcome = true
    }

    /// If Premium has ended, a premium theme falls back to Auto.
    private var premiumBiblesUnlocked: Bool {
        !entitlements.hasLoaded || entitlements.allows(.premiumBibles)
    }

    private func keepThemeAvailable() {
        // Leather Bound waits for the Founder's pass to be checked too.
        if settings.preferences.theme.isFoundersOnly, !supporters.hasLoaded { return }
        guard entitlements.hasLoaded, !entitlements.allows(settings.preferences.theme) else { return }
        settings.preferences.theme = .automatic
    }

    /// Night reading "With Dark Mode" follows the system's appearance. The
    /// app's own colour scheme is pinned by the reading theme, and that pin
    /// reaches the scene and its windows, so `colorScheme` can't tell.
    /// A link from a widget, notification, QR code or another app.
    private func openLink(_ url: URL) {
        // Sign in with Google's callback isn't a link to open (its web
        // sheet takes it; this is only in case one ever arrives here).
        if GoogleOAuth.isCallback(url) { return }
        if !onboardingComplete {
            whatsNew.markShippedFeaturesSeen()
            if !features.hasChosen { features.choose(OptionalFeature.defaults) }
        }
        onboardingComplete = true
        // Opened from a link or widget: go there, not to the welcome.
        welcome.markShown()
        showsWelcome = false
        router.handle(url)
    }

    private func followSystemAppearance() {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        Self.readSystemAppearance(scene, into: settings)
        guard !followsSystemAppearance else { return }
        followsSystemAppearance = true
        let settings = settings
        scene.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (scene: UIWindowScene, _: UITraitCollection) in
            MainActor.assumeIsolated { Self.readSystemAppearance(scene, into: settings) }
        }
    }

    /// The screen's appearance is the system's: the app's pinned colour
    /// scheme never overrides it. Set only on a change, so nothing redraws.
    private static func readSystemAppearance(_ scene: UIWindowScene, into settings: ReaderSettings) {
        let dark = scene.screen.traitCollection.userInterfaceStyle == .dark
        if settings.systemIsDark != dark { settings.systemIsDark = dark }
    }

    /// Moves the night-reading clock on at each edge of the night window
    /// (8 pm and 6 am by default), so the theme changes on time without
    /// redrawing every minute. With Dark Mode, looks at the system's
    /// appearance now and then instead: Dark Mode can come on by itself (at
    /// sunset) while Versely is open, and the pinned scheme hides that.
    private func followNightReading() async {
        while !Task.isCancelled {
            let schedule = settings.preferences.nightReading
            if schedule.theme != .off, schedule.timing == .darkMode {
                followSystemAppearance()
                try? await Task.sleep(for: .seconds(15))
                continue
            }
            settings.nightClock = .now
            guard let next = NightReading.nextChange(after: .now, schedule: schedule, calendar: .current) else { return }
            try? await Task.sleep(for: .seconds(max(1, next.timeIntervalSinceNow + 1)))
        }
    }

    /// Premium given by the owner (public.premium_grants) for this account.
    private func refreshGrant() async {
        guard auth.isSignedIn else {
            await entitlements.refreshGrant(client: auth.client, accessToken: nil)
            return
        }
        // Offline (the token can't refresh): keep what we knew.
        guard let token = try? await auth.accessToken() else { return }
        await entitlements.refreshGrant(client: auth.client, accessToken: token)
    }

    /// Ambient sounds are Premium: stop them if Premium has ended.
    private func keepAmbientAvailable() {
        guard entitlements.hasLoaded, !entitlements.allows(.ambientSounds), ambient.showsControls else { return }
        ambient.close()
    }

    private func refreshWidgets() {
        WidgetSnapshotWriter.applyPendingPlanDays(context: modelContext)
        WidgetSnapshotWriter.refresh(library: library, progress: progress, context: modelContext, isPremium: entitlements.isPremium, theme: settings.preferences.theme, memoriseShown: features.isOn(.memorise))
        // The verse widget's painted backgrounds: drawn once, then only
        // checked (WidgetArt.version redraws them after a change).
        WidgetArtWriter.drawIfNeeded()
        // Whatever changed the widgets (reading, a plan day, Memorize, the
        // Bible) can change the week's reminders too.
        refreshReminders()
    }

    /// The device stays registered for push while any pushed kind is wanted.
    private var wantsPushes: Bool {
        notifications.allows(.groups) || acceptsNudges || wantsReplyPushes
    }

    /// Replies to feedback can be pushed: signed in, something sent, and wanted.
    private var wantsReplyPushes: Bool {
        auth.isSignedIn && feedbackReplies.hasSentFeedback && notifications.allows(.feedbackReplies)
    }

    private var acceptsNudges: Bool {
        features.isOn(.nudges) && notifications.allows(.nudges)
    }

    private struct PushChoice: Equatable {
        let user: UUID?
        let groups: Bool
        let nudges: Bool
        let announcements: Bool
    }

    /// Rebuilds the week of reminders (Settings › Notifications).
    private func refreshReminders() {
        let context = ReminderScheduler.Context(
            preferences: notifications,
            library: library,
            progress: progress,
            modelContext: modelContext,
            features: features,
            entitlements: entitlements,
            goals: goals
        )
        Task { await ReminderScheduler.refresh(context) }
    }
}

struct MainTabView: View {
    @Environment(AppRouter.self) private var router
    @Environment(AudioPlayerService.self) private var audio
    @Environment(AmbientSoundService.self) private var ambient
    @State private var showsNowPlaying = false
    @Environment(FeatureFlagService.self) private var flags
    @Environment(FeaturePreferences.self) private var features
    @Environment(\.palette) private var palette
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    /// iPhone tab bars fit five tabs before iOS adds "More". Like the Bible
    /// app, Search moves to a button (Home, Library) on compact widths so
    /// Home, Read, Library, Explore and Together always fit.
    private var searchIsTab: Bool { horizontalSizeClass == .regular }

    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.tab) {
            Tab("Home", systemImage: "house", value: AppTab.home) {
                HomeView()
            }
            Tab("Read", systemImage: "book", value: AppTab.read) {
                ReaderView()
            }
            Tab("Library", systemImage: "books.vertical", value: AppTab.library) {
                LibraryView()
            }
            if features.isOn(.explore) {
                Tab("Explore", systemImage: "map", value: AppTab.explore) {
                    ExploreView()
                }
            }
            if features.shows(.together, flags: flags) {
                Tab("Together", systemImage: "person.3", value: AppTab.together) {
                    TogetherView()
                }
            }
            if searchIsTab {
                Tab(value: AppTab.search, role: .search) {
                    SearchView()
                }
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        // The system's "More" list (when the tabs don't all fit) in the theme.
        .background(MoreListTheming(palette: palette))
        // What's playing, on every tab but the reader (which has its own bar).
        .modifier(NowPlayingAccessoryModifier(isEnabled: showsPlayer, onOpen: { showsNowPlaying = true }))
        .sheet(isPresented: $showsNowPlaying) {
            NowPlayingSheet()
                .presentationDetents([.medium, .large])
        }
        .environment(\.searchIsTab, searchIsTab)
        .sheet(isPresented: $router.showsSearch) {
            SearchSheet()
        }
        // A church sermon from its link or QR code, over whatever was open.
        .sheet(item: $router.sermonLink) { link in
            NavigationStack {
                ChurchSermonScreen(slug: link.slug)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close", systemImage: "xmark") { router.sermonLink = nil }
                                .accessibilityIdentifier("churchSermon.close")
                        }
                    }
            }
        }
        .onChange(of: router.tab) { keepTabAvailable() }
        .onChange(of: features.enabled) { keepTabAvailable() }
        .onChange(of: searchIsTab) { keepTabAvailable() }
        .task {
            // iPadOS can restore a previously selected tab after launch; a UI
            // test that asked to start in the reader must land there.
            if UITestingOptions.current.startVerse != nil { router.tab = .read }
        }
    }

    private var showsPlayer: Bool {
        router.tab != .read && ((audio.isActive && features.isOn(.listen)) || (ambient.showsControls && features.isOn(.ambientSounds)))
    }

    /// A hidden feature's tab (from a link or notification) falls back to Home.
    private func keepTabAvailable() {
        switch router.tab {
        case .explore where !features.isOn(.explore):
            router.tab = .home
        case .together where !features.shows(.together, flags: flags):
            router.tab = .home
        case .search where !searchIsTab:
            // Folding a Duo: carry on searching in the sheet.
            router.tab = .home
            router.showsSearch = true
        default:
            break
        }
    }
}
