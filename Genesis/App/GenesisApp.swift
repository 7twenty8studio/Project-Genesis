import SwiftData
import SwiftUI

@main
struct GenesisApp: App {
    @UIApplicationDelegateAdaptor(GenesisAppDelegate.self) private var appDelegate
    @State private var library: BibleLibrary
    @State private var settings: ReaderSettings
    @State private var progress: ReadingProgress
    @State private var reader: ReaderViewModel
    @State private var router: AppRouter
    @State private var auth: AuthService
    @State private var sync: SyncService
    @State private var entitlements: EntitlementService
    @State private var supporters: SupporterService
    @State private var assistant: StudyAssistant
    @State private var flags: FeatureFlagService
    @State private var whatsNew: WhatsNewService
    @State private var welcome: MorningWelcome
    @State private var audio: AudioPlayerService
    @State private var ambient: AmbientSoundService
    @State private var pronouncer: WordPronouncer
    @State private var community: CommunityStore
    @State private var features: FeaturePreferences
    @State private var notifications: NotificationPreferences
    @State private var goals: GoalPreferences
    @State private var challengeAutoTick: ChallengeAutoTick
    @State private var attachments: AttachmentTransfers
    @State private var studyResources: StudyResourceLibrary
    private let modelContainer: ModelContainer
    private let groupChallenges: any GroupChallengeBackend
    private let churchSermons: any ChurchSermonBackend
    @State private var hiddenChurches: HiddenChurches
    @State private var feedbackReplies: FeedbackReplies
    private let studyData = StudyRepository.bundled()
    private let wordStudy = WordStudyRepository.bundled()
    private let topics = TopicRepository.bundled()

    init() {
        let testing = UITestingOptions.current
        if testing.isEnabled {
            testing.resetPersistentState()
        } else {
            CrashReporter.start()
        }

        // Read before anything changes it: someone who set up Versely before
        // feature choices existed keeps everything they had.
        let features = FeaturePreferences(existingUser: UserDefaults.standard.bool(forKey: "onboarding.complete"))
        if testing.isSimple { features.choose([]) }
        _features = State(initialValue: features)
        // Read after the UI-test reset, so a test starts from the defaults.
        _notifications = State(initialValue: NotificationPreferences())
        _goals = State(initialValue: GoalPreferences())

        let library = BibleLibrary()
        let progress = ReadingProgress()
        let settings = ReaderSettings()
        let reader = ReaderViewModel(library: library, progress: progress)
        let router = AppRouter(reader: reader)
        _library = State(initialValue: library)
        _settings = State(initialValue: settings)
        _progress = State(initialValue: progress)
        _reader = State(initialValue: reader)
        _router = State(initialValue: router)
        modelContainer = Self.makeModelContainer(inMemory: testing.isEnabled)
        // Available before the first page draws, so highlights show immediately.
        reader.modelContext = modelContainer.mainContext

        // UI tests never touch a real account.
        let auth = AuthService(client: testing.isEnabled ? nil : SupabaseClient.fromConfiguration(), restoresSession: !testing.isEnabled)
        let sync = SyncService(auth: auth, container: modelContainer)
        auth.onSignIn = { [weak sync] user in
            sync?.accountDidSignIn(user)
            Task { await PushNotifications.shared.upload() }
        }
        auth.beforeSignOut = { await PushNotifications.shared.signingOut() }
        _auth = State(initialValue: auth)
        // More translations to download (none in UI tests).
        library.setDownloader(TranslationDownloader(client: testing.isEnabled ? nil : auth.client))
        // Study notes, commentaries and lexicons to download (none in UI
        // tests, which get an empty folder of their own).
        _studyResources = State(initialValue: StudyResourceLibrary(
            directory: testing.isEnabled
                ? URL.temporaryDirectory.appending(path: "StudyResources-\(UUID().uuidString)", directoryHint: .isDirectory)
                : StudyResourceLibrary.downloadsDirectory,
            downloader: StudyResourceDownloader(client: testing.isEnabled ? nil : auth.client)
        ))
        _sync = State(initialValue: sync)

        // Attachment files (Premium): the person's own iCloud, moving any an
        // earlier version left in the Supabase bucket; memory and a fresh
        // folder in UI tests (no network). Builds without iCloud (no
        // Config/Signing.xcconfig) keep files on the device.
        let attachmentStorage: any AttachmentStorage
        var movesEarlierFiles = false
        if testing.isEnabled {
            attachmentStorage = InMemoryAttachmentStorage()
        } else {
            let iCloud: any AttachmentStorage = ICloudAttachmentStorage.configuredContainer
                .map { ICloudAttachmentStorage(containerIdentifier: $0) } ?? UnavailableAttachmentStorage()
            movesEarlierFiles = ICloudAttachmentStorage.configuredContainer != nil
            if let client = auth.client {
                attachmentStorage = MovingAttachmentStorage(iCloud: iCloud, legacy: SupabaseAttachmentStorage(client: client, auth: auth))
            } else {
                attachmentStorage = iCloud
            }
        }
        let attachments = AttachmentTransfers(
            files: testing.isEnabled ? .temporary() : .standard,
            storage: attachmentStorage,
            movesEarlierFiles: movesEarlierFiles
        )
        attachments.userID = { [weak auth] in auth?.user?.id }
        attachments.requestSync = { [weak sync] in sync?.schedule(after: .zero) }
        sync.attachmentTransfers = attachments
        sync.lastVerse = { [weak library] chapter in (try? library?.current.chapter(chapter))?.verses.last?.id.verse }
        AttachmentTransfers.app = attachments
        _attachments = State(initialValue: attachments)

        // UI tests never reach StoreKit: Premium is on only with -uiTestingPremium.
        let entitlements = EntitlementService(override: testing.isEnabled ? testing.isPremium : nil)
        _entitlements = State(initialValue: entitlements)
        EntitlementService.app = entitlements
        // The server learns about the subscription (premium-sync), for the
        // features it checks itself (study-ai). Never in UI tests.
        entitlements.accountID = { [weak auth] in auth?.user?.id }
        if !testing.isEnabled, let client = auth.client {
            let premiumSync = PremiumSyncClient(client: client)
            entitlements.reportToServer = { [weak auth] signedTransaction in
                guard let auth, auth.isSignedIn, let token = try? await auth.accessToken() else { return nil }
                return await premiumSync.sync(signedTransaction: signedTransaction, accessToken: token)?.premium
            }
        }

        // Supporting Versely (VRS-26): the Founder's pass and tips. UI tests
        // never reach StoreKit or the server: -uiTestingFounder or
        // -uiTestingSupporter gives the seal.
        var supporterBackend: (any SupporterBackend)?
        if !testing.isEnabled, let client = auth.client { supporterBackend = SupabaseSupporterBackend(client: client) }
        let supporters = SupporterService(
            backend: supporterBackend,
            overridden: testing.isEnabled,
            override: testing.supporterLevel,
            overrideAlsoTipped: testing.supporterAlsoTipped
        )
        supporters.accountID = { [weak auth] in auth?.user?.id }
        supporters.accessToken = { [weak auth] in
            guard let auth, auth.isSignedIn else { return nil }
            return try? await auth.accessToken()
        }
        // Leather Bound and the Founders' icon are the Founder's pass's own.
        supporters.onChange = { [weak entitlements] level in entitlements?.setFounder(level == .founder) }
        _supporters = State(initialValue: supporters)

        // UI tests get canned answers: no network and no AI cost.
        let backend: StudyAssistantBackend? = testing.isEnabled ? StubStudyBackend() : StudyAssistant.liveBackend(client: auth.client)
        // Server-side switches (Supabase feature_flags). UI tests never ask the
        // server: the assistant is on only with -uiTestingAI.
        let flags = FeatureFlagService(
            client: testing.isEnabled ? nil : auth.client,
            override: testing.isEnabled ? [.studyAssistant: testing.enablesAI, .groups: true, .community: true, .churchSermons: true] : nil
        )
        _flags = State(initialValue: flags)
        _whatsNew = State(initialValue: WhatsNewService(isEnabled: !testing.isEnabled || testing.showsWhatsNew))
        let welcome = MorningWelcome(isEnabled: !testing.isEnabled || testing.showsWelcome)
        _welcome = State(initialValue: welcome)
        _assistant = State(initialValue: StudyAssistant(auth: auth, entitlements: entitlements, library: library, backend: backend, flags: flags, preferences: features))

        // Listening. UI tests use a silent narrator that moves through verses
        // on a timer, and no recorded narration.
        let audioSettings = AudioSettings()
        let audio = AudioPlayerService(
            library: library,
            settings: audioSettings,
            catalog: AudioRecordingCatalog(client: testing.isEnabled ? nil : auth.client),
            narrator: testing.isEnabled ? StubNarrator() : SpeechNarrator()
        )
        audio.onPosition = { [weak reader, weak audioSettings] chapter, verse in
            reader?.audioMoved(chapter: chapter, verse: verse, follow: audioSettings?.followsAlong ?? true)
        }
        // The Lock Screen Live Activity is a Premium widget; never in UI tests.
        // Listening and ambient sounds share it, each with its own row.
        let testingEnabled = testing.isEnabled
        audio.liveActivity.allowsListening = { [weak entitlements, weak features] in
            !testingEnabled && entitlements?.allows(.widgets) == true && features?.isOn(.listen) == true
        }
        audio.liveActivity.allowsAmbient = { [weak entitlements, weak features] in
            !testingEnabled && entitlements?.allows(.widgets) == true && entitlements?.allows(.ambientSounds) == true
                && features?.isOn(.ambientSounds) == true
        }
        _audio = State(initialValue: audio)
        // Ambient sounds: silent in UI tests.
        let ambient = AmbientSoundService(output: testing.isEnabled ? SilentAmbientOutput() : EngineAmbientOutput())
        ambient.liveActivity = audio.liveActivity
        _ambient = State(initialValue: ambient)
        // Hebrew and Greek words said aloud: silent in UI tests.
        _pronouncer = State(initialValue: WordPronouncer(isSilent: testing.isEnabled))

        // Groups and the community. UI tests use an in-memory server with a
        // signed-in person (or none with -uiTestingSignedOut).
        let communityBackend: CommunityBackend
        if testing.isEnabled {
            communityBackend = testing.isSignedOut ? SignedOutCommunityBackend() as CommunityBackend : InMemoryCommunityBackend()
        } else if let client = auth.client {
            communityBackend = SupabaseCommunityBackend(client: client, auth: auth)
        } else {
            communityBackend = SignedOutCommunityBackend()
        }
        let community = CommunityStore(backend: communityBackend)
        _community = State(initialValue: community)
        // Group challenges: in memory in UI tests (the sample group has some).
        if testing.isEnabled {
            groupChallenges = testing.isSignedOut ? SignedOutGroupChallengeBackend() as any GroupChallengeBackend : InMemoryGroupChallengeBackend(community: communityBackend, seeded: true)
        } else if let client = auth.client {
            groupChallenges = SupabaseGroupChallengeBackend(client: client, auth: auth)
        } else {
            groupChallenges = SignedOutGroupChallengeBackend()
        }
        // Church sermons (VRS-18): in memory in UI tests (the sample group is a
        // church with sermons). Signed out, the live one reads link sermons
        // with the anon key.
        if testing.isEnabled {
            churchSermons = InMemoryChurchSermonBackend(community: communityBackend)
        } else if let client = auth.client {
            churchSermons = SupabaseChurchSermonBackend(client: client, auth: auth)
        } else {
            churchSermons = UnavailableChurchSermonBackend()
        }
        _hiddenChurches = State(initialValue: HiddenChurches())
        // Replies to feedback (VRS-25); never asked in UI tests.
        _feedbackReplies = State(initialValue: FeedbackReplies(auth: auth, isEnabled: !testing.isEnabled))
        // Finishing a chapter in the reader ticks it in running reading
        // challenges (the in-memory server in UI tests; nothing signed out).
        let challengeAutoTick = ChallengeAutoTick(
            backend: groupChallenges,
            community: community,
            flags: flags,
            features: features,
            isEnabled: !(groupChallenges is SignedOutGroupChallengeBackend)
        )
        reader.challengeAutoTick = challengeAutoTick
        _challengeAutoTick = State(initialValue: challengeAutoTick)
        let push = PushNotifications.shared
        push.isEnabled = !testing.isEnabled
        push.backend = communityBackend
        // A notification tap goes where it points, not to the morning welcome.
        push.onOpenGroup = { [weak router, weak welcome] id in
            welcome?.markShown()
            router?.openGroup(id)
        }
        push.onOpenPrayerJournal = { [weak router, weak welcome] in
            welcome?.markShown()
            router?.open(.prayerJournal)
        }
        push.onOpenLink = { [weak router, weak welcome] url in
            welcome?.markShown()
            router?.handle(url)
        }
        ReminderScheduler.isEnabled = !testing.isEnabled

        // Verses of the day for Apple Watch (not in UI tests).
        if !testing.isEnabled { WatchConnector.shared.start() }

        GenesisTips.configure(testing: testing.isEnabled)
        testing.apply(settings: settings, router: router)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(library)
                .environment(studyResources)
                .environment(settings)
                .environment(progress)
                .environment(reader)
                .environment(router)
                .environment(auth)
                .environment(sync)
                .environment(entitlements)
                .environment(supporters)
                .environment(assistant)
                .environment(flags)
                .environment(whatsNew)
                .environment(welcome)
                .environment(audio)
                .environment(ambient)
                .environment(pronouncer)
                .environment(community)
                .environment(features)
                .environment(notifications)
                .environment(goals)
                .environment(challengeAutoTick)
                .environment(attachments)
                .environment(\.groupChallenges, groupChallenges)
                .environment(\.churchSermons, churchSermons)
                .environment(hiddenChurches)
                .environment(feedbackReplies)
                .environment(\.studyData, studyData)
                .environment(\.wordStudy, wordStudy)
                .environment(\.topics, topics)
        }
        .modelContainer(modelContainer)
    }

    /// On-device store for highlights, notes and bookmarks. If the store can't
    /// be opened, fall back to memory so the Bible still opens.
    /// `cloudKitDatabase: .none`: the iCloud entitlement (for attachment files)
    /// would otherwise make SwiftData sync through CloudKit too; everything
    /// here syncs through Supabase.
    private static func makeModelContainer(inMemory: Bool) -> ModelContainer {
        let schema = Schema(UserDataSchema.models)
        do {
            return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory, cloudKitDatabase: .none))
        } catch {
            CrashReporter.record(error, context: "ModelContainer")
            do {
                return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
            } catch {
                fatalError("Could not create even an in-memory store: \(error)")
            }
        }
    }
}
