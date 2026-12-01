# Versely (code name Genesis): notes for Claude

A premium, offline-first Bible reader for iPhone, iPhone Duo and iPad
(SwiftUI, iOS 26+, Swift 6). Product requirements live in the PRD the owner
shares; README.md has the architecture.

## Brand
- The app is **Versely** (App Store: "Versely | Bible Study App"; home
  screen "Versely"). Everything a person sees says Versely: strings, es.json,
  Info.plist texts, widgets, watch, notifications, server messages, docs.
- Identifiers: bundle ids `com.7twenty8studio.versely` (+ `.widgets`,
  `.watch`, `.watch.widgets`, `.tests`, `.uitests`), App Group
  `group.com.7twenty8studio.versely`, iCloud container
  `iCloud.com.7twenty8studio.versely`, products
  `com.7twenty8studio.versely.premium.*`, URL scheme `versely://`, push
  payload key `versely`.
- Code names stay Genesis: targets, modules (`@testable import Genesis`),
  folders, Swift types (`GenesisApp`, `GenesisLink`, `GenesisTips`…),
  accessibility ids, defaults keys, What's New ids, widget kinds, SQL
  function names (`genesis_*`), build variables (`GENESIS_*`), Info keys
  (`Genesis*`). People never see them.
- "Genesis" is also the first book of the Bible: never rename the book
  (BibleBook, "Génesis", "Gen", plans, references, tests about Genesis 1).

## Rules that never bend
- Never alter Scripture text. Verse text comes verbatim from the bundled
  SQLite databases. AI features (Phase 3) must never return verse text; the
  app renders verses from the database and visibly labels AI content.
- Bundled Bibles are public domain (KJV, WEB, ASV), plus one owner-approved
  exception: the Bíblia Livre (CC BY 4.0 Brasil, credit kept; owner, 17
  November 2026). Licensed Bibles come
  from the Digital Bible Library (Versely is a distributor) one by one, only
  after the owner confirms that publisher's approval and terms
  (LICENSED_BIBLES.md).
- AI content must be non-denominational and presented as distinct from Scripture.
  The study-ai Edge Function (Claude Haiku 4.5) is told never to quote and
  removes 6+ word runs from the passage; the app labels answers "AI-generated
  study notes · not Scripture" in a separate card. Keep both safeguards.
- Study.sqlite (people/places/events) is CC BY-SA 4.0: keep the attribution
  and LICENSE.txt with it. It holds verse ids only, never verse text.
  Its `translations` table (lang, kind, key, name, other, detail, folded)
  gives Spanish and Portuguese names, event/era/route titles, era summaries,
  aliases and Easton's biographies and place descriptions (`detail`); `StudyRepository(language:)`
  (bundled: `AppLanguage.code`) falls back to English per field and search
  matches both (accents aside). Built from Tools/StudyData/translations
  (manual.json by hand; es/pt.json by translate_study.py, names as spelled in
  the RV1909, modernized, and the Bíblia Livre) by add_study_translations.py,
  which build_study.py also runs. Group labels are `PersonGroup` strings.
  Easton's text: translations/bios/<lang>/NNN.json in 44 batches with each
  entry's source sha (`bios.py export/check/status`), quotations quoted
  verbatim from the RV1909 / Bíblia Livre where Easton quotes a verse
  (`scripture_quotes.py`), the rest translated; only entries that pass
  `bios.py check` reach `detail` (references compared whole by refs.py;
  a misread verse is a `quote_fixes` entry with the corrected reference and
  a reason, never dropped words; tests: Tools/StudyData/test_bios.py). The app labels them
  (`DictionaryText`, "Translated from Easton's Bible Dictionary (1897).
  Not Scripture."). Review notes: bios/NOTES.md and bios/<lang>/review.

## Building
- The Xcode project is generated: `xcodegen generate` from `project.yml`.
  Don't commit `.xcodeproj`.
- Development happens in a Linux container that cannot compile Swift. The
  owner builds with `./Scripts/build.sh` and sends back `build-errors.txt`.
  Write code carefully for Swift 6 strict concurrency (view models are
  `@MainActor @Observable`; SQLite repositories are `Sendable`).
- `Config/Secrets.xcconfig` is git-ignored (Supabase URL + anon key, Sentry DSN).
- `Config/Signing.xcconfig` (git-ignored) sets the team and turns on entitlements
  (App Group, Sign in with Apple, push, iCloud/CloudKit for attachment files).
  Without it builds have no entitlements.
  Apple Developer / App Store Connect steps: APPLE_SETUP.md.
- Privacy manifests: Config/Privacy/<target>/PrivacyInfo.xcprivacy for the app,
  widgets, watch app and watch widgets (resources in project.yml). Declare any
  new required-reason API (UserDefaults CA92.1/1C8F.1 today; no file
  timestamps, boot time or disk space) and any new data sent to the server,
  and keep APPLE_SETUP.md's App Privacy table in step. Sentry ships its own
  manifest. Attachment files in the person's own iCloud (CloudKit private
  database) aren't data collected by the developer; everything else syncs
  through Supabase.
- TestFlight: `./Scripts/testflight.sh` (checks, unit tests, Release
  archive, upload with Xcode's signed-in account; build number = date/time,
  `MARKETING_VERSION` in project.yml is the version testers see).
- UI tests: `./Scripts/build.sh --ui` / `--ui-full`; failures are extracted from
  .xcresult into build/TestResults/*-failures.txt.
- Launch-day demo films: `./Scripts/record_demos.sh` records DemoReelUITests
  (skipped unless GENESIS_DEMO=1) on an iPhone 18 Pro Max simulator with
  `-uiTestingDemo` (adds the demo sermon `launchday1`); marks in build/Demos/marks.
  About ten seconds of real use each, set up off camera before `Demo.start`;
  Themes and Pages are short films joined afterwards.

## Sync
- Supabase schema lives in `supabase/migrations`; every table has user_id,
  updated_at (client edit time, last writer wins), deleted_at (soft delete) and
  server_updated_at (trigger-stamped pull cursor). Keep RLS on every table.
- Local deletions must go through StudyStore so a Tombstone is recorded.
- Every `ModelConfiguration` passes `cloudKitDatabase: .none` (app and tests):
  with the iCloud entitlement SwiftData would otherwise turn on CloudKit sync
  and refuse to open the store (non-optional attributes without defaults).
  CloudKit is used only directly, for attachment files.
- New synced models need: a Remote* row in SyncRows.swift, pull/apply and push
  in SyncService, a table + RLS in a new migration.

## Premium and AI
- Every Bible Versely may offer free is free for everyone (public domain,
  and every licence that costs Versely nothing). Only Bibles whose
  publishers charge a licence fee need Premium (`PremiumFeature.premiumBibles`,
  bible_translations.premium, `Translation.requiresPremium`):
  `BibleLibrary.isLocked` (from `premiumBiblesUnlocked`, set by RootView once
  StoreKit has answered) puts a lock in every Bible picker, opens the
  paywall instead of downloading or reading, leaves them out of parallel
  reading and onboarding, and moves a lapsed reader to a free Bible in the
  same language (`fallback(for:)`); the download stays. bible-file gives a
  Premium Bible's link only with Premium (`hasPremium` in
  _shared/premium.ts: the signed transaction, or the account's grant or
  saved subscription; `PremiumProof`). The Premium screen lists the feature
  only once a Premium Bible exists. Notes, highlights, the prayer journal, reading plans
  and cloud sync (with a free account) are free with no limits, and so are
  Explore's timeline and people. `FreeLimits` holds only the 3 AI answers a
  day, enforced again on the server (supabase/functions/study-ai/lib.ts;
  Premium gets 30 new answers a day). Premium extras are
  `PremiumFeature` cases checked with `EntitlementService.allows` at each entry
  point (the tier table is in PHASE3_SETUP.md). Plans (`PremiumPlan`, `PremiumProduct`):
  Individual $7.99 / $59.99 (Family Sharing off) and Family $12.99 / $99.99
  (Family Sharing on), one subscription group; study-ai accepts all four.
- The study assistant is behind a server-side switch (public.feature_flags row
  `study_assistant`, read by `FeatureFlagService`; off for now). Check
  `StudyAssistant.isEnabled` before showing any AI entry point; study-ai also
  refuses while it's off. UI tests turn it on with `-uiTestingAI`.
- UI tests are free unless launched with `-uiTestingPremium`; the study
  assistant uses `StubStudyBackend` in UI tests (no network, no cost).
- Server logic tests (all functions): `node --experimental-strip-types --test supabase/functions/*/*.test.ts`.
- Supabase SQL: explicit statements, no drops, RLS enabled in plain
  `alter table` lines (the dashboard's checker flags anything else).

## Premium sources, feedback and accounts
- `EntitlementService.isPremium` = App Store subscription, or a grant in
  public.premium_grants (the owner adds rows, now from Studio OS's Apps view
  › Versely Premium grants: by an existing account's email, 1/3/6 months,
  a year or permanent, and removes them; repo 7twenty8-studio-web,
  supabase/pm/009_premium_grants.sql; `refreshGrant` on launch,
  foreground and sign-in, and a saved end date ends it offline too;
  study-ai honours grants too), or in DEBUG builds
  only Settings › Developer › Test as Premium. UI tests' override wins.
- The server knows Premium through public.premium_entitlements (one row per
  account; key = original transaction id, or "<original>:family:<user>" for
  Family Sharing). Filled by `premium-sync` (the app sends its signed
  transaction: `EntitlementService.syncWithServer`, after purchase/restore,
  on sign-in, and on launch/foreground when `PremiumSyncPolicy` says the
  transaction or account changed or a day passed; failures silent, retried
  next time), by study-ai, and kept current by `appstore-notifications`
  (App Store Server Notifications V2; deployed with `--no-verify-jwt`,
  authenticated by Apple's JWS chain; idempotent, 200 for every verified
  notification, 400 otherwise; pure mapping in its lib.ts). Verification and
  ownership rules (products, appAccountToken, Family Sharing, first account
  keeps it) live once in supabase/functions/_shared/appstore.ts (pure, Node
  tests) and _shared/premium.ts (database); never copy them into a function.
  Purchases set `appAccountToken` to the signed-in account id.
- Sign in with Google (no SDK, no package): Supabase's OAuth PKCE flow in
  `ASWebAuthenticationSession` (`GoogleWebSignIn`, shares Safari's sign-ins):
  /auth/v1/authorize?provider=google with an S256 challenge (`OAuthPKCE`,
  `GoogleOAuth` in Core/Cloud/GoogleSignIn.swift), back at
  versely://auth-callback (`GenesisLink.authCallbackHost`; RootView and
  AppRouter ignore it), then /token?grant_type=pkce. Button
  (`GoogleSignInButton`, drawn `GoogleLogo`) under Sign in with Apple, which
  stays first (4.8). Nothing to revoke on deletion. Setup: GOOGLE_SIGNIN_SETUP.md.
- `public.genesis_is_premium()` (security definer, authenticated only):
  an entitlement not expired more than 3 days ago, or an active grant. Use
  it in policies and functions for server-side Premium checks. Its upload
  policy on the old `attachments` bucket (20261016000000) is legacy: the app
  no longer uploads there (files go to iCloud), so nothing in the app
  depends on it.
- Free trial: an introductory offer in App Store Connect (and in
  Config/Genesis.storekit); the paywall shows it when the account is eligible.
- Settings › Send Feedback writes public.app_feedback (insert-only RLS; read
  in the dashboard). Replies (VRS-25, migration 20261201000000): Studio OS's
  Reply box on a Versely feedback card calls ops-dashboard `reply`, which
  saves public.app_feedback_replies (RLS on, no policies), pushes
  (_shared/apnsPush.ts, shared with group-notify; loc-key REPLY_PUSH_KEY,
  link versely://feedback) when the sender was signed in and allowed it
  (app_feedback.notify, `ReminderKind.feedbackReplies`), and emails only
  when asked and an address is on file (FEEDBACK_EMAIL_FROM; pure rules in
  _shared/ops.ts). Tickets (migration 20261204000000): `app_feedback.status`
  open / in_progress / waiting / resolved (`TicketStatus` in ops.ts,
  `FeedbackTicketStatus` in the apps; the person sees Received, In Progress,
  Waiting on You, Resolved), set from Studio OS's Ticket row (ops-dashboard
  `update` with `ticket`) or by a reply (`waiting` when it asks for more:
  "Ask for more info" / Wait for their answer); the person's own answers are
  app_feedback_replies rows with `from_sender`. The app reads
  `my_feedback_tickets(p_reply_key)` (by account, or the device's random
  `reply_key` sent with each message) and changes only through
  `reply_to_my_feedback` (20 a day per ticket; back to in_progress and new
  in the Inbox), `set_my_feedback_resolved` and `delete_my_feedback`
  (tests: supabase/tests/feedback/run.sh). `FeedbackReplies` (iOS and
  Android; pure `FeedbackReplyRules`, checked at most every six hours): a
  Home card while a team reply is unread, Settings › Your Feedback with a
  badge (`FeedbackRepliesView`: Open / Resolved, one row per ticket;
  `FeedbackTicketView`: the conversation, an answer box, Mark Resolved /
  Reopen, Delete). Android has no push yet. Account › Delete Account calls the `delete-account` Edge
  Function (App Store 5.1.1(v)); every table cascades from auth.users. Order
  in `AccountView`: confirm; for a Sign in with Apple account
  (`AuthUser.providers`, checked against auth/v1/user) confirm with Apple
  (`AppleReauthorization`, no scopes; cancelling deletes nothing); delete the
  iCloud attachment zone (`AttachmentTransfers.deleteCloudFiles`); then call
  delete-account with `appleAuthorizationCode` (Apple accounts); the
  function exchanges it and revokes Apple's token (delete-account/lib.ts,
  secrets APPLE_SIGNIN_KEY, APPLE_SIGNIN_KEY_ID, APPLE_TEAM_ID; no tokens
  stored). Deletion never waits on Apple: it returns `appleRevoked`.

## Morning welcome
- Premium (`.morningWelcome`): the first open each day shows
  `MorningWelcomeView` (greeting by name, today's verse verbatim from the
  current Bible, today's plan reading, the person's ambient mix easing in).
  `MorningWelcome` keeps the settings (Settings › Morning Welcome) and the
  once-a-day rule; RootView presents it and skips it when opened from a link.
  UI tests only see it with `-uiTestingWelcome`.
- Map journeys (Paul's three journeys, the voyage to Rome, the Exodus):
  `ROUTES` in Tools/StudyData/build_study.py (`--routes` rewrites them in the
  bundled Study.sqlite; Tools/StudyData/test_routes.py). Stops are places
  (markers); a (lat, lon) pair between them is a point the line passes
  without a marker (route_path, `Route.path`), only where a straight line
  would contradict the text (under Cyprus, around Edom). The Exodus is the
  traditional southern route, labelled as one; Succoth is pinned to Egypt's.
- Explore: the timeline, people and places are free; family trees
  (`PremiumTeaser`), the Map tab and the reader's Context panel need
  `.historicalContent`.

## Word study, journaling, reading touches
- Word study (Premium, `.wordStudy`): Resources/Study/WordStudy.sqlite, built
  by Tools/StudyData/build_wordstudy.py from STEPBible TAHOT/TAGNT/TBESG
  (CC BY 4.0), Strong's Hebrew via Open Scriptures (CC BY 4.0) and Matthew
  Henry's Concise Commentary (public domain); keep LICENSE.txt and
  `WordStudyRepository.attribution`. Hebrew/Greek shown verbatim; English
  verses always come from the Bible databases. `VerseStudyView` opens from the
  selection bar (Word Study); free accounts see two words and a teaser.
- Original parallel Bible (Premium, `.wordStudy`): "Original (Hebrew &
  Greek)" in the reader's Read in Parallel menu (`OriginalParallelView`). The
  Hebrew (Leningrad, TAHOT, table word_forms) or Greek is joined from
  WordStudy.sqlite's words verbatim (`OriginalText`: no space after a maqaf,
  a paseq set apart; nothing else added). The Greek matches the Bible being
  read: table greek_words holds four editions rebuilt from TAGNT (bits
  `GreekEdition`: Nestle-Aland 28, Westcott-Hort, Textus Receptus
  (Scrivener 1894), Byzantine (Robinson-Pierpont 2005)): each edition's
  words, its own spelling where TAGNT records one (otherwise NA28's) and
  its order (slot). `OriginalSource.greek(for:)` (GreekEdition.swift) is the
  one place that gives each Bible its edition: KJV → TR, RV1909 → TR
  (closest), WEB → Byzantine, ASV → Westcott-Hort (closest; the 1881
  revisers' text), NIV → Nestle-Aland (closest; its map splits KJV
  3 John 14 into 14–15). Every Bible offers Original, YouVersion ones
  included (owner's decision, 31 October 2026; the Premium lock stays):
  one without a line is shown beside Nestle-Aland, the header naming it
  without claiming it as the source (`OriginalSource.parallelGreek`,
  `isKnownSource`), and read with the KJV's numbering
  (`OriginalVersification.parallelMap`); a licensed Bible that numbers
  verses differently gets a map, and any Bible a line. The header names it
  ("Greek: Textus Receptus (the KJV's source)", "Hebrew: Leningrad Codex")
  with an About sheet (`OriginalSourceSheet`). Verses line up through
  `OriginalVersification` (KJV ids; the WEB's Romans doxology; the
  RV1909's 44 differences in VersificationTables.swift, generated by
  Tools/BibleData/align_versification.py). Interlinear (word,
  transliteration, gloss) and tapping a word (`OriginalWordSheet`: grammar
  via `Morphology`, definition, every use). Dotted words: in the shown
  edition but not in its `comparison` (TR/Byz vs Nestle-Aland, NA/WH vs TR;
  `OriginalWord.isNotInComparison`, from greek_words.found); the sheet
  shows the other edition's word there, if any. Spelling-only differences
  aren't dotted. Hebrew Only / Greek Only (`reader.original.only`) hides the
  translation column. Listening with follow-along marks and scrolls to the
  verse in both parallel views (`ParallelFollowAlong`, `PlayingVerseMark`).
  Free accounts see the first two verses of a chapter and a
  teaser. Hebrew uses the bundled Noto Serif Hebrew, Greek EB Garamond.
  Word study elsewhere (VerseStudyView) reads the TR, through
  `OriginalVersification` for the Reina-Valera (English Bibles share the
  KJV's numbers).
  Lexicon entries (gloss, definition, derivation; not "In the KJV") are in
  Spanish and Portuguese: WordStudy.sqlite's `lexicon_translations` (lang,
  strongs, …), read by `WordStudyRepository(url:language:)` (bundled:
  `AppLanguage.code`) with English per entry where missing;
  `LexiconEntry.isTranslated` shows `translatedNote` ("…Not Scripture.").
  Built from Tools/StudyData/translations/lexicon (`lexicon.py
  export/check/status`: 74 batches with source shas; Hebrew/Greek words,
  numbers, STEPBible codes and sigla checked verbatim; `SOURCE_FIXES` for
  slips in the English and `ARTICLE_FIXES` for misplaced articles, both
  written into the English lexicon too by `fix_database`) by add_lexicon_translations.py, which
  build_wordstudy.py also runs. Review notes: translations/lexicon/NOTES.md.
  The word-by-word meanings in a verse (STEPBible's TAHOT/TAGNT English
  glosses, CC BY 4.0) are in Spanish and Portuguese too (VRS-6): the
  bundled Glosses.sqlite (separate from WordStudy.sqlite; `glosses` keyed
  by FNV-1a of "strongs␟morph␟gloss", `occurrence_glosses` for a verse
  that needs another word, `awaiting` for uncertain meanings), read by
  `OriginalGlosses` through `WordStudyRepository.words(inVerses:)`
  (`OriginalWord.englishGloss`, `awaitsReview` shows "(?)" and
  `awaitingReviewNote`; `translatedNote` and `attribution`, the CC BY
  credit, wherever they show). English where a gloss is missing. The
  gloss language is the reader's, never the app's (`GlossLanguage`,
  `GlossLanguageChoice`, "reader.original.glossLanguage"): by default the
  Bible being read (RV1909 → Spanish, Bíblia Livre/O Livro → Portuguese,
  others English), or English/Español/Português from the Original header's
  Word Meanings menu; passed as `glossLanguage:` to `words(in:)`. Built
  from Tools/StudyData/translations/glosses (`glosses.py
  export/status/check/context`: 58 batches with source shas; brackets,
  marks, numbers, question particle ¿ as "acaso"/"porventura", "will"
  never querer, verse reading required for supplied verbs) by
  add_gloss_translations.py; sources, pinned STEPBible commit and
  checksums in SOURCES.md, rules in INSTRUCTIONS.md, notes in NOTES.md.
  Only translations from sources whose licences allow translation and
  redistribution (owner, 19 November 2026): Global Bible Tools' es/pt and
  TAGNT's Spanish column stay out until their terms are confirmed.
  Uncertain meanings stay awaiting review until a qualified reviewer signs
  them off in reviewed.json (by hand); passing the checks never does.
  Matthew Henry's Concise Commentary is in Spanish and Portuguese too:
  `commentary_translations` / `introduction_translations` (English per
  section where missing; `isTranslated` shows `translatedCommentaryNote`),
  his Scripture quotations verbatim from the RV1909 / Bíblia Livre in
  `commentary_quotations` (italics, `quotationCredit`). Built from
  Tools/StudyData/translations/commentary (`commentary.py
  export/check/status`: 102 batches with source shas; numbers and
  references checked, quotations verbatim) by add_commentary_translations.py,
  which build_wordstudy.py also runs. Henry's text is shown complete, never
  cut; the SWORD module's lost/doubled lines and misprints are fixed only
  where an independent copy has the text (translations/commentary/
  source_fixes.json, each with a reason, `commentary.fix_database`); `CommentaryAboutSheet` (About This Commentary) names the edition (a
  later abridgment) and its historical context. Passage-specific editorial
  notes are paused (owner, 19 November 2026): the proposals wait in
  translations/commentary/editorial-proposed.json, and `editorial_notes`
  ships empty (only an `editorial.json` would fill it). Review notes:
  translations/commentary/NOTES.md.
  Grammar stays English (and the commentary where it has no translation):
  when the Bible or the app isn't English, the Original header, the word
  sheet and VerseStudyView say so
  (`WordStudyRepository.needsEnglishNote`).
- Pronunciation (free): `PronounceButton` on `OriginalWordSheet` (word and
  dictionary form) and `LexiconEntryView` says the word with the device's
  Hebrew (he) or Greek (el) voice via `WordPronouncer` (environment; silent
  in UI tests; `AudioSession` user `.pronunciation`; pauses listening).
  Only the spoken copy is simplified (`PronunciationText`: Hebrew without
  cantillation, Greek monotonic); the word shown stays verbatim.
  `PronunciationNote` says it's modern pronunciation, or how to add a voice.
- Handwritten pages (free): `Note.drawing` (PencilKit data, external storage),
  synced as base64 in notes.drawing (≤ 2 MB; larger stays on the device),
  and as Versely Ink in notes.ink (docs/HANDWRITING_FORMAT.md; JSON shared
  with Android, `VerselyInk` pure, `NoteInk` to and from PencilKit,
  fixtures/ink.json tested on both). iOS reads `drawing` first, else `ink`.
  Migration 20261129000000 ran 27 November 2026, so `VerselyInk.syncs`
  and Android's `InkFormat.SYNCS` are on; `NoteInkBackfill` pushes every
  page once per device.
  Journal entries offer `JournalPrompts`.
- Reading touches: `ReaderPreferences.largeInitial` (restyles, never changes,
  the first letter; verse 1's number is dropped), `pageTurnSound`
  (`PageTurnFeedback`, a system sound so no audio session; page-turn-1…5.caf
  are five loudness levels of a Pixabay recording, built by
  Tools/Sounds/make_page_turn.py and credited in Resources/Sounds/SoundCredits.txt;
  `pageTurnVolume` picks one) and `pageTurnHaptic` (medium, `pageTurnHapticStrength`).

## Premium look and feel
- Look (`.premiumThemes`): `ReaderPreferences.initialStyle` illuminated (an
  ornament image as an NSTextAttachment before verse 1, the real letters kept
  invisible so the text stays verbatim), Premium fonts (Crimson Pro, Source
  Serif 4, Spectral; OFL, built by Tools/Fonts/make_fonts.py), Premium app
  icons (all but the standard one), and `ChapterMoments` (a gold ribbon on
  finishing a chapter or plan day; UI tests only with `-uiTestingMoments`).
  Without Premium the reader falls back to plain/New York, keeping the choice.
- Night reading stays in the normal reader (no separate night screen): the
  Night theme (free, warm dark page) and Starlight (Premium via
  `.premiumThemes`, night-blue paper with faint stars and a clear night sky
  over it, `StarlightSkyView`: 20 twinkling stars, a faint Milky Way and a
  shooting star every 3–8 s, rules pure in `NightSky` (Swift Testing). It's
  above the opaque pages, so it keeps out of the words: margins and the
  band above the running head (`skyBand`, paged reading only), the haze
  fading out before the text (`hazeFade`, no visible edge). 20 fps, 60 only
  while a star shoots; Reduce Motion: gentle fades, no shooting stars).
  Seasonal touches (`SeasonalEffectView`): autumn maple, oak and birch
  leaves, spring petals and whole blossoms on a breeze, winter snow at
  three depths (dots far away, stellar/fern/plate crystals near) with gusts
  and corner frost, summer light with dust in the beams and a butterfly
  every 90 s (`ButterflyFlight`: a wandering path, beats and glides,
  its head turned the way it flies); the shapes are unit paths in
  Genesis/Shared/SeasonShapes.swift, shared with the drifting widgets
  (`SeasonShape`); Reduce Motion shows the painted still (`paintedMoment`).
  The morning welcome shows the theme's effect behind it at 70%.
  `ReaderPreferences.nightReading` ("At night, switch to" Off/Night/Starlight,
  and "When": `NightReadingTiming` `.darkMode` (default) or `.hours` with
  start/end hour; schedules saved before `timing` existed keep `.hours`)
  is decided by the pure `NightReading.theme(for:dayTheme:now:calendar:systemIsDark:premium:)`;
  `ReaderSettings.effectiveTheme(for:premium:)` resolves it for RootView and
  the reader (`nightClock` is moved on at each window edge; `systemIsDark`
  comes from the window scene's traits, since the app's own colour scheme
  is pinned by the theme). Starlight
  without Premium falls back to Night, keeping the choice. UI tests never
  switch unless launched with `-uiTestingNight` (then it's always night).
- Scene themes (Premium via `.premiumThemes`, after Summer in the
  picker): Forest, Ocean and Hearth (`ReaderTheme.scene`, `ThemeScene`,
  pure geometry and motion). The owner-approved illustrations (generated
  22 November 2026 in Versely's illustrated style; originals untouched in
  Tools/Themes/Originals) are built by Tools/Themes/make_scenes.py into
  ThemeScene* images (Ocean's swells cut out as two layers, its far crest
  line softened). `ThemeSceneView` draws the scene behind the live text
  (pages are clear: `PaperTexture.pageColor`/`surroundColor`), then a
  soft elliptical shade behind the words (`SceneShade`). Forest fills the
  height; Ocean is 1.18× tall, lowered with its swells (30% of them
  below the screen, `OceanSwells.sink`) while its clouds are drawn again
  8% higher (`oceanSky`, faded out in the plain sky), so both keep
  clear of the words; wider screens get mirrored copies. Hearth has no picture (owner, 23 November 2026: a glow from
  the whole foot, not a fire in one spot): `HearthGlow`, drawn amber
  rising from the bottom with two bright patches drifting along it.
  An area wider than tall (iPad sideways, the open Duo, the spread)
  gets the wide Forest (`ForestWide`, ThemeSceneForestWide*, from
  Originals/forest-wide.png: trees at both edges, a misty clearing),
  one copy pushed out past each side so its trees fill only the outer
  13% (`edgeShare`, like the tall picture on an iPhone) and both pages
  sit over the mist, blended in the clearing; never the tall one
  repeated. `ReaderLayout.sceneFootRoom` ends
  pages above the swells and the glow's bright band (none for Forest); scrolling
  text passes behind them (the scene's foot drawn again, feathered).
  Motion: Forest's two mist layers (`ForestMist`) and its boughs swaying
  (`ForestSway`: only boughs and needles, the canopy in three layers
  from make_scenes.py, its bands moving most at the top while the trunks
  stay still over them; floor repainted 23 November 2026 without roots), Ocean's
  swells rising and settling out of step (`OceanSwells`), Hearth's embers
  rising from across the foot at uneven moments, as high as the glow,
  fading as they climb (under the words),
  and a slow glow (`HearthSparks`). 30 fps, only while Gentle Motion (`seasonalEffects`)
  is on, Reduce Motion off, not in Low Power Mode, the app active and
  the reader on screen; otherwise the still at `ThemeScene.stillTime`.
  The scene fills the whole reading area (the live size) and moves
  under clear pages with either page turn. Page Curl needs opaque
  pages, so only while a page turns (a finger down on the pages, or an
  animated turn) each page is painted with the scene's still
  (`SceneStill`, taken at that moment while it moves, its half in a
  spread; also before the curl asks for its next page) with, while it
  moves, the live scene over it in step with the one behind
  (`setLiveScene`), so a held curl never pauses it; taken off only
  once no finger is down and nothing turns (`paintStill`,
  `takeStillOffWhenIdle`), so quick turns back and forth never curl a
  clear page over the text. The running head
  and page number get a soft shadow. Picker swatches show a still glimpse.
  Deferred: Cedar and Leather Bound (with their curl), Ocean's rain.
- Widgets: every widget is free in its Classic look at every size, so
  nothing added from the gallery turns into a locked card (`WidgetAccess`
  in Genesis/Shared). Premium is what people choose inside a widget: the
  verse widget's backgrounds, categories and From Your Reading, and the
  reading theme's colours. A Premium choice without Premium shows the
  Classic look (and the verse of the day) with a small `PremiumTag`, never a
  locked card. Only the Memorize widget stays Premium (`PremiumLockedView`;
  the gallery preview, `WidgetSnapshot.galleryPreview`, uses the real
  entitlement so it says so before it's added). Premium widgets use the reading theme (colours
  carried in `WidgetSnapshot.theme` as hex, since the extension can't use
  ThemePalette); free ones the brand's look (`WidgetPalette`: cream and
  copper, walnut in dark mode). Every `Eyebrow` starts with the kit's V
  (`VerselyMark`, GenesisWidgets/Brand).
- Verse widget options (`VerseWidgetIntent`, an AppIntentConfiguration on
  the unchanged "DailyVerse" kind; the default `.verseOfTheDay` is what
  widgets installed before it show): Verse of the Day and Random Verse are
  free; the categories (`VerseCategory`: hope, peace, faith, strength,
  comfort, love, gratitude, guidance) and From Your Reading are Premium (the
  verse of the day with a Premium tag otherwise). `VerseWidgetSource` (Genesis/Shared) holds the
  rules and `VerseWidgetSchedule` the rotation (random and categories every
  3 hours, the others at midnight). The extension never opens a Bible:
  `WidgetSnapshotWriter` writes the text verbatim (`randomVerses`, 24 a day;
  `categoryVerses` and `readingVerses` for Premium) via `WidgetVerses`,
  from the person's Bible, or the KJV where their Bible numbers a passage
  differently (`OriginalVersification`). Categories are ids only in
  Genesis/Core/Widgets/VerseCategories.swift (15–30 whole sentences each,
  ≤ 3 verses, no psalm titles), checked by
  Tools/WidgetData/check_verse_categories.py and VerseWidgetTests. From Your
  Reading picks from `ReadingProgress.recentChapters` (last 7 days) a verse
  that's a whole sentence of 60–220 characters (`ReadingVersePicker`).
- Widget Styles (Settings, `WidgetStylesView`, open to everyone): every
  `WidgetArtStyle` previewed at small/medium/large with today's verse, drawn
  by the widget's own views (`VerseWidgetContent` + `VerseWidgetBackdrop`;
  GenesisWidgets/WidgetStyle.swift, VerseWidgetContent.swift,
  KeepsakeWidgets.swift, SeasonalMotion.swift and the Keepsake/Brand images
  are also built into the app, project.yml; no WidgetKit-only modifiers in
  them). The choice (`WidgetStylePreference`, "widgets.verseStyle") travels
  in `WidgetSnapshot.verseStyle` (`publishVerseStyle` writes it at once);
  Premium styles show `PremiumBadge` and open the paywall.
- Verse widget backgrounds (`VerseWidgetIntent.background`: "Chosen in
  Versely", `.app`, the default, follows Widget Styles; the others mirror
  `WidgetArtStyle` for one widget's own look; Classic is free; Paper,
  the seasons, Night, the scenes (Forest, Ocean, Hearth: the reader's
  `ThemeSceneView` still, drawn by `WidgetArtCanvas`; light ink) and Your
  Photo are Premium, Classic with a Premium tag otherwise).
  The app draws the painted ones once into the App Group
  (`WidgetArtWriter.drawIfNeeded` from RootView's widget refresh, a
  moment after launch and one picture at a time so it never freezes the
  app; bump `WidgetArt.version` to redraw; seasonal art kept to the edges) and keeps
  the person's photo there (Settings › Widget Photo,
  `WidgetPhotoSettingsView`: ≤ 2400 px JPEG, no metadata; Adjust Photo,
  `WidgetPhotoFramingView`, drags and pinches it per widget size, the pure
  `PhotoFraming` (Swift Testing) giving the crop, saved as photo-<shape>.jpg). Pictures only:
  the widget draws the verse over them verbatim, in `WidgetArtInk` colours. Vintage
  (a postcard: cream stock, a stamp and postmark, ruled eyebrow, italic
  citation) is drawn by the widget itself (`VintageBackground`).
  The seasonal backgrounds drift (`SeasonalMotionLayer`,
  GenesisWidgets/SeasonalMotion.swift) on huge wheels centred above-left
  (a drift down and left, flutter and spin; Night's stars turn with glints
  and two shooting stars, Summer has five butterflies, three crossing left to right and two right to left, on wandering paths, their wings beating in bursts and glides like the reader's (`WingBeatMask`: a turning disc uncovers each wing, since turning alone never narrows one), Hearth's embers rise
  on a wheel turning the other way), turned continuously by
  WidgetKit's private `_ClockHandRotationEffect` (`ClockHandMotion`, built
  at runtime from its Codable form as ClockHandKit does; owner's decision,
  24 November 2026, knowing App Review may object: `isEnabled` is the
  switch). Where it isn't available (and in the app's previews) the
  timeline has an entry every minute for an hour (`SeasonalDrift.entryDates`)
  and each moves the pieces 4 s further, gliding over 2 s; then only pieces
  near the widget are drawn (`DriftCull`) with light leaves
  (`SeasonShapes.lightLeaf`) and no per-piece shadow, or WidgetKit's render
  budget gives the grey placeholder. Behind the words in the content,
  edge-masked; nothing with Reduce Motion.
  Keepsakes (Premium; `WidgetArtStyle.isKeepsake`, GenesisWidgets/KeepsakeWidgets.swift):
  Instant Photo, Pressed Flowers, Film Strip, Typewriter, Library Card and
  Calendar Page, after the owner's light Canva mockups (linen, cream cards,
  sage/terracotta, EB Garamond bundled in the widget via UIAppFonts, the
  system American Typewriter). Pictures are `KeepsakeImage` JPEGs in the
  widget bundle, built by Tools/WidgetArt/make_keepsake.py from the owner's
  Canva AI and ChatGPT originals (kept untouched with their C2PA manifests
  in Tools/WidgetArt/Originals); paper behind the Typewriter, Library and
  Calendar cards, the date written on the pad and stamped on the pocket
  (`PhotoWithMark`); Instant Photo and Film Strip use Your Photo first.
  Anything missing is drawn. Never ship Canva library content or Canva fonts.
- Live wallpapers (`LiveWallpaperMaker`, Premium `.premiumThemes`): Lock
  Screen + a season saves a Live Photo (2.5 s at 30 fps, 1080×2340, frames
  of `VerseImageCanvas` with `seasonTime` moving; still and movie paired by
  maker note 17 / content identifier + still-image-time). Not offered for
  a YouVersion Bible's text.
- Verse images (`VerseImageView`, free): Square, Story and Lock Screen
  (`VerseImageShape.lockScreen`, 1290×2796, the verse kept below the clock
  and above the buttons, a faint `LockScreenGuide` in the preview only,
  seasonal art kept to the sides). Save to Photos (`PhotoLibrarySaver`,
  add-only, NSPhotoLibraryAddUsageDescription) and Instagram Stories
  (`InstagramStories`: Meta's pasteboard + instagram-stories:// URL, shown
  only when GENESIS_FACEBOOK_APP_ID is set and Instagram is installed).
- Year in Review: free shares one card; with `.readingInsights`, up to three.

## Memorise Scripture
- Premium (`.memorise`), shown with Plans & Prayer. Games (`MemoryGame`):
  Fill the Gaps, Word Order and Speed Round use only the verse's real words
  and finish on the exact text; results feed the schedule only when the verse
  is due (never as Easy). Levels Seed → Cedar come from mastered passages;
  the practice streak is local (`MemoryProgress`, UserDefaults). `MemoryVerse` (SwiftData,
  synced as `memory_verses`) stores the passage's verse ids, translation and
  `MemorySchedule` (a gentle SM-2); never the text. Memorize's Bible menu
  (`MemoriseBiblePicker`, `BibleLibrary.memoriseTranslationID`, defaults
  "memorise.translation") offers Automatic or any `memoriseBibles` (never
  YouVersion, never a locked Premium Bible). `memoryTranslation(for:)`: the
  picked Bible when it has the passage; on Automatic the saved Bible while
  it's in the reader's language, else the Bible being read (premium tools). Hints are the passage's
  opening words, verbatim (`MemoryHint.opening`), never altered text.
- The Memorise widget reads `WidgetSnapshot.memorise` (written with the
  entitlement); deep link `versely://memorise`.

## Premium widgets
- `.widgets` ("Widget styles": the verse widget's backgrounds and Premium
  options, the reading theme's colours, and the listening Live Activity).
  Every widget itself is free, the Memorize widget aside (`.memorise`).
  The Today's Reading widget ticks via `TogglePlanDayIntent`,
  which leaves `PendingPlanDays` in the App Group for the app to apply;
  the listening Live Activity (`ListeningActivityController`: one activity
  with a row for the Bible read aloud, set by `AudioPlayerService`, and one
  for ambient sounds, set by `AmbientSoundService` (also needs
  `.ambientSounds`), so both can be paused when both play; it ends when
  neither is left; buttons are `LiveActivityIntent`s that call
  `ListeningControl`). Shared types live in Genesis/Shared/WidgetIntents.swift.
- Home's greeting ("Good morning, Jeovanni", `HomeGreeting`) names the
  person only while signed in: the morning welcome's name, else the
  sign-in's first name (`AuthUser.name`, from user_metadata full_name/name:
  Google's; Apple's only on the first Sign in with Apple, which the app
  asks for (`.fullName`) and saves as full_name via `setFullName`; older
  saved sessions read it once through `refreshNameIfMissing`), else the first word of their group display
  name; signed out it has no name.
- Apple Watch (verse of the day, free since 1.0 so the watch app is never a
  locked screen for App Review): GenesisWatch + GenesisWatchWidgets
  targets, fed by `WatchConnector` (WatchConnectivity application context,
  `WatchPayload`). Embedded in the iPhone app (a dependency of Genesis in
  project.yml), so every build needs the watchOS platform installed in Xcode;
  `./Scripts/build.sh --watch` also builds it on its own.

## Phase 4: audio, groups, community
- Audio: `AudioPlayerService` (device voices via `SpeechNarrator`, recordings
  via `RecordingPlayer`, catalog in public.audio_recordings). UI tests use the
  silent `StubNarrator`. Recorded narration must be public domain.
- Ambient sounds (Premium, `.ambientSounds`): `AmbientSoundService` mixes the
  bundled loops (`ambient-*.m4a`, built by Tools/Ambient/make_ambient.py;
  sources and licences in Resources/Ambient/AmbientCredits.txt) through
  `EngineAmbientOutput`; UI tests use `SilentAmbientOutput`. Narration and
  ambient share the session through `AudioSession.begin/end`; don't call
  AVAudioSession directly.
- What's playing shows on every tab but the reader as a tab-bar accessory
  (`NowPlayingAccessory`, iOS 26.1+) that opens `NowPlayingSheet` with full
  controls for both; the reader keeps its own listening and ambient bars
  (while both play, `AudioMiniPlayer` holds the ambient row,
  `AmbientControlsRow`, so there's one player).
- Groups and community: `CommunityBackend` (Supabase, `InMemoryCommunityBackend`
  in UI tests). The database enforces membership, leader-only actions, author
  names, the word filter and rate limits; keep it that way rather than trusting
  the app. The community feed comes from `community_feed()` so anonymous
  authors stay anonymous; `user_id` on community_posts isn't readable.
- Group plan progress: `group_progress_summary(p_group)` (members only) feeds
  each member's bar; any day can be marked read and has its own discussion
  (Every Day of the Plan). The Group Progress widget (Premium) reads
  `GroupWidgetSnapshot` (App Group file written by `GroupDetailModel`).
- Group roles: one owner (`groups.owner_id`), moderators (role `'leader'`,
  which the owner also has, so "leader" checks mean owner or moderator) and
  members. Only the owner chooses moderators, hands the group over
  (`transfer_group_ownership`) or deletes it; moderators remove, ban
  (`group_bans`, no rejoining) or mute (`muted_until`) members but never
  other moderators or the owner (`genesis_can_moderate`). Optional join
  approval (`requires_approval`, `group_join_requests`). Reports on group
  posts reach the group's moderators (`group_reports`, `review_group_report`);
  three hide a post or prayer until reviewed. App: `GroupPermissions`,
  `GroupModerationView`; the in-memory backend mirrors every rule.
- Group challenges (free): reading, memorise, streak and prayer
  (`group_challenges`, check-ins only through `set_challenge_checkin`,
  progress from `group_challenge_progress`; no rankings). Separate
  `GroupChallengeBackend` (`\.groupChallenges`, in memory in UI tests).
  Memorise challenges store verse ids only; the passage is shown verbatim
  from the person's Bible.
- Anything people post needs report, block and (for its author) delete:
  `.contentActions(...)`. App Store guideline 1.2.
- Switches: `groups` (on) and `community` (off until the owner moderates).
- Topic search: Resources/Study/Topics.sqlite (Nave's, CC BY 4.0 via BibleData),
  built by Tools/TopicData/build_topics.py; ids only, never verse text.
  Its `translations` table (lang, kind topic|entry, key, text, folded) gives
  Spanish and Portuguese topic names and headings; `TopicRepository(language:)`
  (bundled: `AppLanguage.code`) falls back to English per row, search matches
  both (accents aside) and a translated topic shows `translatedNote` ("…Not
  Scripture."). Batches in Tools/TopicData/translations (`naves.py
  export/check/status/fix`, Easton's checks: whole references, quotations
  verbatim from the RV1909 / Bíblia Livre, fixed phrases, the app's names);
  only passing items reach the table (add_topic_translations.py, which
  build_topics.py also runs). Review notes: translations/NOTES.md and
  <lang>/review.
- Translation downloads: public.bible_translations + the public `bibles`
  bucket; Tools/BibleData/package_translation.py builds a file and its row.
  Public-domain (or licensed) translations only.
- Licensed Bibles (DBL): Tools/BibleData/import_dbl.py turns a DBL text
  bundle (metadata.xml + USX) into the same format, verbatim (footnotes,
  intros and titles left out; \nd as capitals; the translation's headings
  and psalm titles kept; joined verses in `verse_spans`, shown "16–17" via
  `Verse.lastVerse`/`numberLabel`, and found by any verse they hold). Files
  go in the private `licensed-bibles` bucket (migration 20261017000000),
  fetched through the `bible-file` Edge Function (ten-minute signed link,
  only while the row is enabled with rights 'licensed'). `Translation.isLicensed`
  (its `license` isn't "Public domain"/"Dominio público") puts the copyright
  statement under every chapter (`Chapter.copyrightNotice`), on its card and
  in the parallel view; BibleLibrary removes a licensed download whose row
  left the catalog; the study assistant reads a public-domain Bible in the
  same language instead, so licensed text never reaches the AI service.
  Per-licence terms and the request list: LICENSED_BIBLES.md.
- YouVersion Platform Bibles (terms agreed in writing, LICENSED_BIBLES.md
  › 5): rows in public.youversion_bibles (migration 20261019000000; id
  keeps the publisher's casing, "NIrV"; `yvp_id` is the Platform's id;
  `version` bump = rebuild on devices). The `yvp-bible` Edge Function
  (secret YVP_APP_KEY, never in the app) returns one book in the app's
  format, parsed from the Platform's chapter HTML by yvp-bible/lib.ts
  with the DBL importer's rules (Node tests); chapters are shared through
  `public.yvp_chapter_cache` only as long as the Platform's Cache-Control
  allows (`cachePolicy`/`isFresh` in lib.ts; "public, max-age=3600" today;
  never private/no-store/no-cache; expired rows deleted hourly), which
  YouVersion confirmed is how caching complies. Every request to the Platform takes
  a token from one pace shared by all readers (`yvp_take_token`, 150 a
  minute, burst 20; migration 20261024000000): the Platform blocks bursts
  for five minutes far below its hourly 10,000, and a block it gives is
  saved (`yvp_block`) so nobody asks during it. A call that can't get its
  turn within 55 s answers 429 with `retryAfter`; the app waits and carries
  on by itself (chapters fetched so far are in the shared cache). A download
  started by the person keeps going after they leave Versely
  (`ContinuedDownloads`, a BGContinuedProcessingTask with iOS's progress;
  identifiers com.7twenty8studio.versely.download.* in project.yml);
  stopped from iOS's progress, it pauses with its books kept. The app builds the Bible on the device
  (`YouVersionBibleBuilder` → `BibleFileWriter`, same schema as
  build_bibles.py plus a `footnotes` table) as a `DownloadableTranslation`
  with `youVersionID`, in memory, stored sealed (`BibleProtection`:
  AES-GCM, key in the Keychain, this device only; opened into memory with
  `SQLiteDatabase(contents:)`); a chapter opened online after its
  Cache-Control lifetime is fetched again and patched in
  (`refreshIfStale`, `YouVersionFreshness`); `format` < 2 rebuilds on
  Wi-Fi; the row leaving the catalog removes it. The publishers' agreements
  (Biblica: confidential, keep its text out of anything public; Lockman)
  require every footnote shown (`Footnote`, markers that open
  `FootnoteSheet`, in Read in Parallel too: `ParallelFootnotes`, lettered
  as the reader letters them), encryption, a link to the publisher on the notice under
  every chapter (`publisher_url`, `.publisherLink`) and a yearly download
  count (`record_youversion_download`); LICENSED_BIBLES.md › 5. `Translation.isYouVersion`: always
  free, never `requiresPremium`; no Premium feature shows its text: use
  `library.premiumToolsTranslation` / `premiumToolsRepository` (a
  public-domain Bible in the same language; RV1909 is installed along with
  a Spanish one) in Memorize (and its widget), the Apple Watch, the morning
  welcome, word study, lexicon entries, the Map's verses and journal
  export (every other widget, in any look or option, shows the YVP Bible
  like Premium themes in the reader: Heather's 20 October 2026 email kept
  only paid tools such as Memorize out; owner's decision, 28 October 2026);
  listening is
  refused (we told YouVersion it isn't read aloud). People are told on the
  Bible's card, once in an alert in the reader (`youVersion.noteShown`), in
  What's New; the Premium screen and Settings say "The YouVersion Bible
  App is free" (the Terms ask it of apps that charge). No YouVersion logo.
  `yvp-catalog` (owner tool, ops secret) lists the Bibles our key can use.
- Global Reading Library (the Bibles screen, `BibleDownloadsView`): Bibles by
  language, most read first, as `TranslationCardView`s. A language menu
  (each language with a Bible, then All Languages) filters both installed
  Bibles and downloads; it opens on the current Bible's language
  (`ReadingLibrary.defaultLanguage`; the app's at setup), never changes the
  app's own language, and groups regions under their language (O Livro,
  pt-PT, under Português, its row saying "Português (Portugal)",
  `AppLanguage.regionalName`). The reader's quick Bible menu (and its Read
  in Parallel list) lists every installed Bible grouped by language, the
  current Bible's first (`ReadingLibrary.groups`); it's for switching, so
  nothing is filtered out there. Home's Bibles on This Device
  (`HomeBiblesSection`) shows one language at a time: language chips with
  counts (only with two or more languages; they wrap, never scroll away),
  then that language's Bibles, the one being read first, four at a time
  with Show all (`ReadingLibrary.shelf`, never hides just one); it goes
  back to the current Bible's language when that changes. Also
  `TranslationGuideView` ("Which Bible is right for me?"). Logic in
  `ReadingLibrary`; details (`TranslationProfile`: approach, reading level,
  rights, popularity) come from bible_translations columns, falling back to
  `TranslationProfile.builtIn`. Free, like every Bible.

## Feature choices
- Onboarding: `OnboardingHeroView` first (icon, wordmark, drawn misty
  mountains, Get Started, "Go beyond the verse."; always the brand's own
  colors, `BrandColors` in Genesis/Shared), then `OnboardingWelcomeView`
  (Read, Listen, Pray, Together; Together only while groups or community
  are on; Skip), then the translation (`OnboardingBibles`: free catalog
  Bibles in the app's language are offered first and chosen, so a Spanish
  iPhone starts in the Reina-Valera, downloaded by
  `BibleLibrary.downloadAndRead` while setup carries on; a bundled Bible
  meanwhile or offline), then "Make Versely yours". The
  launch screen is the icon (LaunchLogo) on cream. Pictures: the owner's
  ChatGPT originals in Tools/Onboarding/Originals, cleaned (painted
  checkerboards, stray specks) by Tools/Onboarding/make_onboarding.py into
  Assets.xcassets/Onboarding*; Tools/Welcome/make_welcome.py draws
  WelcomeMountains and scales the logo kit (project files
  branding/versely-logo-kit) into WelcomeIcon, WelcomeWordmark and
  LaunchLogo. App icons come from the same kit.
- People choose optional features at setup ("Make Versely yours") and in
  Settings › Features (grouped by `OptionalFeature.Area`): `FeaturePreferences`
  (plans, prayer, memorise, listen, ambientSounds, wordStudy, explore,
  studyAssistant, insights, moments, together). Reading, notes, highlights,
  bookmarks, search and the Bibles library are always on. The morning welcome
  keeps its own `MorningWelcome.isOn`, also shown in Settings › Features.
  A feature shows only if its server switch allows it *and* the person
  wants it: use `features.shows(_:flags:)` / `isOn(_:)` at every entry point
  (tabs, Home cards, reader menus and selection bar, Settings rows, What's
  New `feature:`). Home routes for a hidden feature (widgets, notifications)
  land on `FeatureOffView` via `HomeRouteDestination`.
- Every optional feature added from now on (e.g. the Sermon Companion) gets
  its own `OptionalFeature` case and switch, never a ride on another's. A new
  case starts on for people with a saved choice (the "features.known" list
  shows it's new); give it `legacyParent` if it splits an older switch.
- Hiding never deletes data. One-time tips use TipKit (`GenesisTips`),
  hidden in UI tests.
- The prayer journal is free with no limits (no `PremiumFeature`, nothing in
  `FreeLimits`): passages (`PrayerPassage`, verse ids only, synced as
  prayers.passages), timeline, search, a gentle `PrayerStreak` and
  `PrayerStatistics`.
- Prayers live only in the journal: notes no longer offer a Prayer kind
  (`NoteKind.allCases` leaves out `.prayer`, kept only to read old rows).
  `StudyStore.movePrayerNotesToJournal` (RootView on launch, SyncService
  after each pull) turns old prayer notes into `Prayer`s (id from
  `PrayerNoteMove.prayerID`, so devices agree), handwritten ones into
  journal notes, with tombstones for the notes.

## Sermon Companion
- Free, no limits (no `PremiumFeature`, nothing in `FreeLimits`); its own
  switch `OptionalFeature.sermons` ("Sermon Notes", Study area). Reached from
  the Library's Sermons shelf (iPhone and iPad), `HomeRoute.sermons` (a Home
  card on Sunday mornings only, `SermonSunday`) and versely://sermons.
- `Sermon` (SwiftData, synced as `sermons`, migration 20261013000000):
  title, preacher, church (free text; `SermonGrouping.churchSuggestions`),
  `preachedAt`, optional series, `passages` (`PrayerPassage` verse ids only,
  never text), `isFavourite`, and the notes as Markdown text in `body`
  (`SermonMarkdown`: **bold**, *italic*, "## ", "- ", "1. ", "> "). The
  editor shows them formatted, never the marks: a rich TextEditor
  (AttributedString + `AttributedTextSelection`) converted both ways by
  `SermonRichText` (line styles in `SermonLineStyleAttribute`, bullets shown
  as "• ", Return carries a list on and an empty item ends it). The PDF
  export reads `SermonMarkdown.blocks` + `inline`.
- List: `SermonGrouping` (this week, then by month; or by church), favourites,
  search (`SermonSearch`). Passages show verbatim from the current Bible and
  open in the reader.
- Church Mode (`sermons.churchMode`, remembered): Night palette, larger text,
  "Look Up a Verse" (`SermonLookup`, English or Spanish names) that inserts
  the reference and attaches the passage, the idle timer held through
  `ScreenAwakeKeeper` (always restored), and a one-time TipKit Focus tip.
  Recording, photos and Pencil pages are the Premium journal extras
  below (AI for sermons is still for later).
- Hidden features pause: Prayer Journal off removes pending prayer reminders
  (`PrayerReminders.follow`, from RootView) and resumes them when on;
  Memorise off writes the widget snapshot with `memorise.isHidden`.

## Church sermons (VRS-18)
- Free; Versely 1.0.5; server switch `church_sermons` plus
  `groups.sermons_enabled` per church, which people set themselves in
  Church Studio while `church_self_serve` is on (`create_sermon_church`,
  `set_church_sermons`, migration 20261122000000; `StartChurch`). A church is a group: owner and
  moderators publish, members read members-only sermons, anyone with the
  link reads link sermons. Plan, rules and checkpoints: CHURCH_SERMONS.md.
- All reads and writes through the migration 20261120000000 functions
  (`published_sermon`, `save_church_sermon` with the loaded draft version,
  `publish_church_sermon`, `restrict_church_sermon`…); never write the
  tables directly. Readers get only the published revision (details, cover,
  audience and outline as published), never the draft. Quoted words are
  never published: KJV, WEB, ASV, RV1909 and Bíblia Livre quotations go out
  as the translation's code (`genesis_quote_translation`) for readers to show
  from their own verbatim copy; others are references only. Verse ids are
  checked against `bible_verse_counts`. Tests:
  supabase/tests/church_sermons/run.sh.
- The web reads references with supabase/functions/_shared/references.ts
  (same reading as ReferenceParser.swift; shared cases in
  fixtures/references.json; book data from BibleBook.swift via
  Tools/BibleData/export_reference_books.py, rerun when BibleBook changes).
- Church Studio and the guest page live in web/ (sign-in: Apple, Google, or the app's email and password through `/auth/password`; Next.js 16, Vercel root
  web/; web/README.md). Looks: Versely Cream (default), Daylight, Warm Dark
  and Match device, and the screen language, both in the header's
  `PrefsMenu` before sign-in, remembered in cookies `vs_theme` / `vs_lang`
  (web/src/lib/prefs.ts); the screen language never changes a sermon's
  language or the reader's Bible. The editor: Outline / Details / Publish
  beside a phone-width preview (Edit / Preview on phones). The home's
  Studio's church page shows the group's invite code (`InviteMembers`:
  Invite People shares the app's invitation text, Copy code, New Code via
  `new_invite_code`), read from groups ("Members read" policy). The home's
  "View a sample sermon" shows when NEXT_PUBLIC_VERSELY_SAMPLE_SERMON is a
  link sermon's slug. The app's church page gives leaders Open in Church
  Studio (`ChurchSermonLink.studio(church:)`). Guest pages are never cached (unpublish applies on
  the next request); covers only through the `sermon-cover` function
  (`sermon_cover_access` as the caller, every request; no client SELECT
  policy on the bucket, so no signed links). The import review is saved
  with the draft (`draft_review`) and enforced by publish_church_sermon. Imports run in the browser and every one is compared word
  for word with its source; Publish waits for the review list. Passages on
  the web come from the five free Bibles' bibles/web/v1 files
  (Tools/BibleData/export_web_chapters.py) and, while `web_youversion` is
  on, the YouVersion Bibles with youversion_bibles.web_allowed (owner, 21
  November 2026; `youversion_web_bibles()`, text through the
  `yvp-web-passage` function with secret YVP_WEB_APP_KEY, sharing
  yvp-bible/platform.ts's pace and cache): every footnote, the publisher's
  link, at most two chapters, never cached in the browser. A pastor's
  "NIV" label opens in the NIV (`startingBible`). Web text in English, Spanish
  and Portuguese in web/src/lib/messages.ts (tested).
- App (Genesis/Core/ChurchSermons, Genesis/Features/ChurchSermons):
  `ChurchSermonBackend` (`\.churchSermons`; Supabase, or
  `InMemoryChurchSermonBackend` in UI tests, mirroring the rules) reads
  `published_sermon`, `group_sermons` (published, live rows only),
  `search_sermon_churches`, `report_church_sermon`, covers through
  sermon-cover (asked each time shown, never saved) and counts through
  sermon-events. Links: `ChurchSermonLink` (https://versely.7twenty8studio.com/s/<slug>,
  Associated Domains `applinks:`, and versely://sermon/<slug>) →
  `AppRouter.openSermon` → a sheet over any tab (`ChurchSermonScreen`,
  reloaded on each open, sign-in and return to the app). Church groups show
  `GroupSermonsSection`; Together has Find a Church (`ChurchSearchView`,
  names only, no location). `PublishedSermonView`: the outline as
  published, passages in `ChurchPassageSheet` verbatim from the person's
  Bible (or the quoted free Bible if installed) through
  `VersificationMap.ownRange(forKJV:through:)`, Copy per section, series,
  report, and Hide Sermons from a church (`HiddenChurches`, on the device).
  Notes: Take Notes makes a private `Sermon` with `sourceSermonID`
  (`ChurchSermonNotes`, details and passages only), synced as
  sermons.source_sermon_id (sent only when set) and kept after an
  unpublish. Switch `OptionalFeature.churchSermons` (needs `church_sermons`
  and `groups`); What's New "church-sermons" behind the flag.
  Locations and Times (like YouVersion's events; migrations 20261124000000
  and 20261125000000): `groups.sermon_locations` (≤ 10 places: name, the
  address in parts (street, city, region, postal_code, country; the
  database works out the one-line `address`), up to 20 `gatherings`, each
  a weekday or a date with an "HH:MM" time and a note, picked from menus
  and a calendar in Studio; plain `address`/`times` typed earlier still
  show), shown as lines in the reader's language (web/src/lib/locations.ts,
  `ChurchLocation.scheduleLines`; weekly by day, then future dates), set only through `set_church_locations` (owner and
  moderators; Studio's church page, `LocationsEditor`), read through
  `published_sermon` (`locations`, same readers as the sermon). Every
  sermon page shows a Locations and Times button and the list with
  directions (Google Maps link on the web, Apple Maps in the app,
  `ChurchLocation.mapsURL`), and ends with "Join us for <next sermon>"
  when the series' next one is published, else "Join us" over the list. Counts are
  Product Interaction, not linked (privacy manifest, APPLE_SETUP.md).
- Church roles (migration 20261126000000, owner-approved plan): Owner,
  Admin (a group's moderator, role 'leader', called Admin only in a church,
  `GroupStanding.title(inChurch:)`), Preacher (`group_members.preacher`, a
  member who writes, publishes, restricts and deletes the sermons they
  started, sees the church's other published sermons read-only and the
  reports on their own, shares the invite code but never renews it, no
  settings or people) and Member. Only the owner chooses admins, hands the
  church over or turns sermons off; owner and admins choose preachers; a
  preacher can step down. Set through `set_church_role` (Studio's People,
  `church_people`; the app's Members menu, `GroupPermissions.canChoosePreacher`,
  `setChurchRole`); `set_member_role` clears the flag. Sermons stay with
  the church; admins hand one over with `change_sermon_owner`; Studio shows
  Started by / Last edited by (`church_sermons.updated_by`, stamped by a
  trigger). Write checks go through `genesis_can_edit_sermon(row)` and
  `genesis_can_write_sermons(group)`; `my_sermon_churches` returns
  owner/admin/preacher.
  The owner can close the church from Studio too (`CloseChurch`, the
  church's name typed to confirm; `delete_group`, as the app's Close Group).
- Fill-in-the-blank handouts (owner's plan, 22 November 2026; migration
  20261128000000; CHURCH_SERMONS.md › Handouts): Studio's Make Blank writes
  `[[answer]]`, `[[answer|hint]]` or `[[...]]` (an open blank) into
  headings, paragraphs and list items only, never quotations or
  Scripture (imports too: `importBlanks`, "___" becomes a blank waiting
  for its answer, which blocks Publish). Publish numbers them `[[n]]`
  and keeps the key in the revision (`church_sermon_revisions.blanks`).
  `church_sermons.answers`: reveal (default, "After I reveal them"), now
  or never; a reveal (`reveal_church_sermon_answers`) is for one revision,
  so a republish starts hidden. `published_sermon` gives `blanks` without
  answers until revealed (never in page source or payloads), `answers`
  and `revision`. Check Answers and Show Answers come together, only with
  the key; Practice Again is a fresh try that never touches saved
  answers. Saved work is private and per revision: in the app
  `Sermon.handouts` (`SermonHandout`, synced as sermons.handouts, ≤ 10,
  with the outline and the key only once revealed, so it opens and checks
  after an unpublish), on the web only in the browser
  (`versely.handout.<slug>.<revision>`). Rules once in web/src/lib/blanks.ts
  and `SermonBlanks` (case, accents, spacing and outer punctuation don't
  count). App: `HandoutModel`, `HandoutViews`, `SavedHandoutView` (Sermon
  Notes' Your Handout). Printing is for later.
- Bold, italic and underline in outlines (owner, 30 November 2026):
  headings, paragraphs and list items carry "**bold**", "*italic*" and
  "__underline__" marks in their text (nothing new in the database). One
  reading everywhere: web/src/lib/emphasis.ts, `SermonEmphasis` (iOS,
  Genesis/Core/ChurchSermons; Android, core:cloud), shared cases in
  supabase/functions/_shared/fixtures/emphasis.json. Copy and section names
  leave the marks out. Studio edits them as they look (RichText.tsx:
  B / I / U and ⌘B/I/U; headings have no Bold); pasted HTML and Word files
  keep them (html.ts). Quotes and Scripture never carry them. Versions
  before this show the marks as typed.
- Release checks: CHURCH_SERMONS_PILOT.md maps every acceptance check to its
  test or hand steps. Browser checks: web/e2e/run.sh (Playwright, axe,
  stand-in server mock.mjs; keep it passing when the guest page or Studio
  changes). The Universal Links file defaults to Team ID 4XTR53RY2V.

## Launch day giveaway (28 November 2026)
- web/ `/launch` (entry: first name, email, optional news; a number per
  email, `giveaway_enter`, no account) and `/launch/host` (projector: draws
  for volunteers and the final golden ticket picked by `giveaway_draw` in
  the database, no-shows, open/close entries, the two-player game timer, an
  offline draw from paper ticket numbers; the winner is shown by first name, and "Find a number" searches entries by name; `?scene=volunteer|raffle|timer` shows one part without controls for the show's OBS browser sources, keys still working from OBS's Interact window). "Forgot your number?" on /launch shows it again from the same email (`giveaway_find`, also after entries close). Host calls need an ops admin
  (`genesis_is_ops_admin()`, public.ops_admins). Tables giveaway_events /
  giveaway_entries / giveaway_draws (migration 20261127000000, RLS on, no
  policies; emails never leave the database). Entry is free, no purchase or
  download, never tied to reviews. Tests: supabase/tests/giveaway/run.sh,
  web/src/lib/giveaway.test.ts.

- Screenshare for the show: OBS Sharing on 7twenty8studio.com (Services ›
  OBS Sharing, repo 7twenty8-studio-web, src/lib/obs-sharing; host page,
  OBS dock, share and OBS source pages), WebRTC peer to peer over a public
  Supabase Realtime broadcast channel `obs-share-<room>` (no table). iPhone
  screens come from Tools/Mirror (7Twenty8 Mirror, ReplayKit + WebRTC,
  installed from Xcode, never on the App Store), speaking that protocol.
  Its App Store copy is Tools/MirrorOBS ("Mirror OBS", bundle ids
  com.7twenty8studio.mirrorobs(.broadcast), App Group
  group.com.7twenty8studio.mirrorobs): a 7-day free trial (a free non-consumable
  IAP `…trial`, "7-Day Trial", 3.1.1) then a one-time $4.99 unlock (`…unlock`), StoreKit 2 in
  Store.swift, access copied to the App Group for the extension; free copies
  only through Apple offer codes (no own codes, 3.1.1). Pages: OBS Sharing ›
  mirror and mirror/privacy. Listing and steps: its README and APP_STORE.md.

## Journal extras (Premium)
- `PremiumFeature.journalExtras`, checked with `EntitlementService.allows` at
  each entry point; core prayers and sermon notes stay free. Free accounts
  see the Attachments section as a `PremiumTeaser` (anything already attached
  still shows), and the editors' extras menu (`JournalExtrasMenu`: Templates,
  Export PDF; the journal's "Export as PDF") opens the paywall. No switch of
  its own: everything lives inside the prayer journal and sermon notes, so
  their switches hide it; hiding never deletes attachments.
- `Attachment` (SwiftData, synced as `attachments`, migration
  20261014000000): owner kind (prayer|sermon) + owner id, kind
  (photo|audio|pdf|drawing), byte size, duration, page count, caption,
  sort order; local-only `needsUpload`. The file is NOT in SwiftData: it's
  Application Support/Attachments/"<id>.<ext>" (`AttachmentFiles`; a fresh
  temporary folder in UI tests), so a synced attachment can exist before its
  file is downloaded and players/PDFKit get file URLs.
- No count limits (files live on the person's device and in their own
  iCloud, so they cost Versely nothing): prayers hold photos and recordings;
  sermons also PDFs and Pencil pages. One file ≤ 250 MB (CloudKit's asset
  limit, `AttachmentLimits.maxFileBytes`). Photos go through
  `AttachmentMedia.preparedPhoto` (≤ 1600 px, JPEG 0.7, no metadata, so no
  location); recordings AAC mono 32 kbps, stopping itself after 4 hours
  (`VoiceRecorder`); drawings are `PKDrawing` data edited with the
  handwritten-notes page. The section footer and the recorder tell people
  files are saved on the device first, then copied to their private iCloud.
- Audio goes through `AudioSession` (`.recording`, `.voiceNote`), never
  AVAudioSession directly. Sermon recording shows the "Some churches ask…"
  reminder. Camera and microphone texts are `NS…UsageDescription` in
  project.yml; their Spanish is generated into
  Genesis/Resources/InfoPlist.xcstrings by build_catalogs.py (from es.json).
- Files sync through the person's own iCloud, never Versely's storage:
  `ICloudAttachmentStorage` (CloudKit private database, container
  iCloud.com.7twenty8studio.versely from Info.plist `GenesisICloudContainer`,
  set by Signing.xcconfig with the entitlement; one zone per account
  "Attachments-<user id lowercase>", one `AttachmentFile` record per file
  named "<attachment id>.<ext>" with the file as a CKAsset). Without the
  container (unsigned builds) `UnavailableAttachmentStorage` keeps files on
  the device. `MovingAttachmentStorage` wraps it with the old Supabase
  bucket (`SupabaseAttachmentStorage`, read and emptied only): uploads go to
  iCloud and remove any bucket copy, downloads fall back to the bucket and
  move the file, and once per device (`attachments.movedToICloud`) every
  local file is queued again. `AttachmentTransfers` (environment object,
  `InMemoryAttachmentStorage` in UI tests) uploads after SyncService pushes
  the rows, retrying with `AttachmentTransferQueue` (30 s doubling to 6 h,
  saved in UserDefaults), and shows iCloud off/full (`problem`) under
  attachments; downloads lazily when shown (placeholder meanwhile);
  deleting an attachment (or its prayer/sermon, which soft-deletes its
  attachments with tombstones through StudyStore) removes the local file and
  queues removal of the stored one. Pulled deletions remove the local file.
  Deleting the account deletes its iCloud zone (`deleteCloudFiles`); the
  delete-account function empties any bucket folder left.
- Templates (`JournalTemplate`): prayer (ACTS, gratitude, praying for
  others, lament, morning offering; plain headings) and sermon (main points,
  Scripture/Observation/Application, questions, outline; Markdown). The
  app's words in the app's language, never Scripture; they fill an empty
  body or go in at the cursor as new paragraphs.
- PDF export: `JournalExportBuilder` (MainActor; passages verbatim from the
  current Bible with its abbreviation, photos and drawings from local files,
  recordings and PDFs listed) → `JournalExport` (Sendable) →
  `JournalPDFRenderer` (UIGraphicsPDFRenderer + TextKit, title page, reader
  font resolved for Premium, Markdown rendered, ligatures off so the text
  extracts exactly, "Made with Versely" footer; Letter in the US/Canada, A4
  elsewhere). `JournalExportSheet` previews it and shares it with ShareLink.

## Study Library
- Downloadable study packs, like Bibles: public.study_resources (migration
  20261015000000, RLS: anyone reads enabled rows) + the public `study`
  bucket. Built by Tools/StudyResources/build_resources.py (one SQLite
  shape: info, notes, introductions, articles, article_verses, lexicon;
  raw DEFLATE + SHA-256); bump a pack's version in `PACKS` to update
  installed copies (on Wi-Fi). Upload steps: PHASE4_SETUP.md › 6.
- Free: tyndale-notes, tyndale-dictionary (CC BY-SA 4.0, Tyndale) and
  es-palabras (unfoldingWord es-419 Translation Words, CC BY-SA 4.0).
  Premium (`.wordStudy`): the lexicons pack (BDB via Open Scriptures, LSJ
  via STEPBible, CC BY 4.0) and the public-domain commentaries (jfb, mhc,
  barnes, gill, clarke, wesley, calvin, keil-delitzsch, treasury-of-david,
  burkitt). Keep each pack's `attribution` shown on its About page.
- Packs hold verse ids only (KJV numbering; other Bibles map through
  `OriginalVersification`), never verse text: verse links open
  `StudyPassageSheet`, verbatim from the current Bible. Commentaries carry
  the "one writer's explanation, shown apart from Scripture" note; keep it.
- App: `StudyResourceLibrary` (environment, Application Support/
  StudyResources, installed.json; temp folder and no network in UI tests),
  `StudyResourceRepository` (queries), `StudyMarkup` (the packs' light
  Markdown and verse:/article: links; `StudyText` is the assistant's).
  Own switch `OptionalFeature.studyLibrary`. Entry points: the selection
  bar's Study action (`ReaderSheet.resources`, `VerseResourcesView`:
  Notes and Commentary tabs), Library's toolbar (`StudyResourcesView`) and
  BDB/LSJ sections in `LexiconEntryView`.

## Rating prompt (VRS-23)
- Only the store's own prompt (`requestReview`; Play's in-app review on
  Android), never a question of ours first (5.6.1; Google forbids review
  gating), never tied to rewards. `ReviewPromptRule` (pure; shared cases in
  fixtures/review_prompt.json, Android `ReviewPromptRule.kt`): 7+ days in
  use, 5+ reading days, once per app version (MARKETING_VERSION, not the
  build) on this device, 30+ days apart; a new phone or reinstall starts
  fresh (owner, 30 November 2026; nothing on the server). Good moments call
  `ReviewPrompter.shared.goodMoment()`: a chapter or plan day finished
  (`ChapterMoments`), a milestone banner, a prayer marked answered;
  `ReviewPromptPresenter` (RootView `.reviewPrompts`, Android
  `ReviewPromptPresenter` in AppShell) asks 1.5 s later unless setup, the
  morning welcome, the background or listening. Settings › Rate Versely
  (App Store id 6822881349, write-review link) counts as asked. Never in UI
  tests. Only App Store / Play copies keep the real record (`ReviewBuild`,
  from `AppTransaction`'s environment; Android: installed by Play); TestFlight,
  Xcode and debug copies keep their own ("review.record.test"), reset from
  Settings › Developer, so testing never uses up a version's ask (VRS-27).

## Supporting Versely (VRS-26)
- Settings › Support Versely (`SupportVerselyView`): the Founder's pass
  (`com.7twenty8studio.versely.founder`, non-consumable, $19.99) and three
  tips (`.tip.small/.medium/.large`, consumables, $2.99/$6.99/$14.99;
  `SupportProduct`), App Store only (3.1.1; Ko-fi stays out of the app,
  owner 30 November 2026). Separate from Premium both ways: Premium never
  includes them and they unlock nothing Premium has.
- Seals (`SupporterLevel`, `SupporterSeal`): gold Founder, copper Supporter
  (any tip); no numbering. Pictures from the owner-approved Runway art in
  Tools/Supporters/Originals, built by make_supporter_art.py (also the
  Founders' app icon, `AppIconChoice.founders`). A Founder who also
  tipped holds both (`SupporterService.held`) and picks Gold, Copper or
  Both in Support Versely › Seal to Show (`SealChoice`, `SealChoiceSection`;
  both show, gold first, until chosen), kept on the device and as
  supporters.shown_seal (migration 20261203000000, `set_supporter_seal`,
  `my_supporter_seals`); `group_member_seals` gives one row per seal shown.
  Server tests: supabase/tests/supporters/run.sh. Android: with its
  purchases, later.
- `SupporterService` (environment): the higher of this Apple Account's
  purchases (`Transaction.all`; Info key SKIncludeConsumableInAppPurchaseHistory
  so tips restore) and the signed-in account's (`my_supporter()`), cached;
  purchases carry `appAccountToken`; sent to `supporter-sync` (pure rules in
  supabase/functions/_shared/supporters.ts) when they or the account change;
  refunds marked by appstore-notifications. Migration 20261202000000
  (supporter_purchases, supporters, supporter_grants for seals the owner
  gives by hand, like premium_grants; RLS on). It tells
  `EntitlementService.setFounder`. UI tests: `-uiTestingFounder` /
  `-uiTestingSupporter`, never StoreKit.
- Founders get Leather Bound (`ReaderTheme.leather`, `ThemeScene.leather`,
  `LeatherBound`: the page of an open leather-bound Bible, tall and wide
  pictures from Tools/Themes/make_leather.py, drawn from slices
  (`Picture`: gilt, rules, corners and gutter at their own scale, plain
  paper cut or drawn longer on a tall page, drawn narrower rather than
  cut on the open book so its curving edges never break); a tall area shows
  the gilt fore-edge on the right, a wide one the gilt on both sides, as
  the open book while two pages of text show, else one page (the left
  page and its mirror, no gutter). Pages of text live only on the cream
  page (`Book.paper`; on the open book the top sheet only, in from the
  stacked gilt edges, `wideSheetEdge`/`wideSheetFoot`; `ReaderLayout.insideBook`; the page and scroll views
  padded to it), so a curl lifts only the page (its still cropped to the
  paper, `setSceneStill(window:area:)`), a slide moves the words inside
  the book (clear pages, like the other scenes) and scrolling never
  leaves the page; words keep off the rules and gutter (`outerRoom`,
  `gutterRoom`). Owner, 30 November 2026: no whole-book pictures on
  leather. Gentle Motion adds candlelight, motes and a glint along the
  gilt (gilt masks), all under the words). `isFoundersOnly`: locked for everyone else, Premium
  too; the lock opens Support Versely, not the paywall.
- Opt-ins, both off by default: the seal in one's groups' member lists
  (`group_member_seals`) and, for Founders, a chosen name in the Founders'
  Thank You list (`founders_thank_you()`, `FoundersThankYouView`), asked
  once in the thank-you moment (`SupportThanksView`).
- Later (not yet): Android purchases (with Play Billing), a Founders' widget
  style, sponsoring a church (owner: not yet).

## Notifications
- Settings › Notifications (`NotificationSettingsView`): "Allow Notifications"
  (master; off silences everything, each choice kept) and one switch per
  `ReminderKind` (verse of the day, daily reading, reading plan, Memorize,
  prayer, Sunday sermon notes, weekly recap, group announcements), with a
  time where it has one. `NotificationPreferences` (UserDefaults, environment)
  keeps them; new kinds start off except prayer and groups (already asked
  for). Kinds of a hidden feature aren't listed or sent; Memorize needs
  Premium. A one-time Home card (`NotificationInviteCard`) offers the verse of
  the day and the reading reminder; either answer hides it.
- Local notifications only (no server): the pure `NotificationPlanner`
  (Swift Testing) plans a week ahead (≤ 7 per kind, ids
  "versely.reminder.<kind>.<day>", well under iOS's 64); `ReminderScheduler`
  gathers the data and replaces the pending week whenever RootView refreshes
  widgets (launch, foreground, background, data change) or the settings
  change (`version`), so reading today drops today's nudge and a ticked plan
  day drops its reminder. Verse text verbatim from the person's Bible.
  Messages are kind, never guilt (streak, gentle comeback after 3 days).
  Taps open `userInfo["link"]` (versely://) through `PushNotifications.onOpenLink`
  → `AppRouter.handle` (insights added). Prayer reminders pause when the
  journal is hidden or `.prayer` is off. The device stays registered for
  push (`PushNotifications.allowsGroupAnnouncements`) while Group
  Announcements or Nudges from Friends is wanted; which of the two arrive is
  kept on the server (profiles.accepts_announcements / accepts_nudges, set by
  RootView through `set_accepts_announcements` / `set_accepts_nudges`).
  Answered-prayer anniversaries (`.prayerAnniversary`, on by default, 9:00):
  a year or more after `Prayer.answeredAt`, one a day, the oldest first
  (29 February → the 28th). Nothing is scheduled or asked in UI tests
  (`ReminderScheduler.isEnabled`).

## Goals, streaks and nudges
- Free. `OptionalFeature.goals` ("Goals & Milestones", Daily area) and
  `.nudges` ("Group Nudges", Community area, needs the `groups` switch,
  starts the way Groups & Community was). `GoalPreferences` (environment,
  UserDefaults `goals.*`) keeps the daily goal (`ReadingGoal`: chapters
  opened or minutes in the reader today, `ReadingProgress.chaptersRead(on:)` /
  `secondsRead(on:)`), streak shields (on by default) and the milestones
  already celebrated. Settings › Goals & Streaks and `HomeRoute.goals`
  (`GoalSettingsView`); Home shows `GoalHomeCard` under Progress.
- Streak shields: `ReadingStreak.walk` (pure) covers a single missed day
  between two reading days, at most one per 7 days; covered days keep the
  streak but don't add to it. RootView sets `progress.streakShieldsActive`
  (choice and switch), so every streak (Home, widgets, reminders) follows.
- Milestones (`Milestones`: streak, chapters, books, answered prayers,
  passages by heart; `Milestones.Stats.current` counts only shown features):
  `MilestoneBanner` on Home shows one at a time, once each. The first look
  marks everything already reached quietly (no parade for existing readers).
- The daily reading reminder follows the goal: met → none today; started
  but not met → "Almost there" with what's left.
- Nudges: a fixed friendly message, no free text (nothing to moderate).
  `send_group_nudge` (migration 20261018000000) checks both in the group,
  groups on, sender not muted, no block either way, receiver accepts nudges,
  one per person per 20 h, 10 a day; then the app calls group-notify
  `{ nudgeID }`, which pushes loc-key "%@ is praying for you. Read with me
  today?" (an app string, so it's read in the receiver's language; keep the
  `String(localized:)` in GroupMembersView). The wave button is on each
  member row (`GroupDetailModel.nudge`); the in-memory backend mirrors the rules.

## Operations dashboard and alerts
- Owner-only page at /admin on the 7twenty8 website (repo
  7twenty8-studio-web, src/app/admin; public anon key only), backed by the
  `ops-dashboard` Edge Function (checks public.ops_admins by lower-case
  email) and `ops-alerts` (no-verify-jwt; pg_cron every 5 min and 13:00
  UTC, authenticated by the Vault's ops_cron_secret via
  `ops_cron_secret_matches`). Sources: app_feedback, content_reports,
  Sentry (SENTRY_*), TestFlight feedback (ASC_*); email via Resend
  (RESEND_API_KEY, OPS_ALERT_EMAIL). Priority rules and emails are pure in
  supabase/functions/_shared/ops.ts (Node tests); triage state in ops_items.
  Setup: OPS_SETUP.md. Any new kind of report should be added there too.

- Every new user-facing feature gets a one-time announcement in
  `WhatsNewCatalog.all` (Genesis/Core/WhatsNew/WhatsNew.swift) with a new,
  never-reused id. Features behind a Supabase switch set `flag` so the note
  appears when the switch turns on. UI tests only see it with `-uiTestingWhatsNew`.

## Languages
- Screens are in English, Spanish and Brazilian Portuguese (String Catalogs:
  Genesis/Resources/Localizable.xcstrings and GenesisWidgets/Localizable.xcstrings).
  Don't edit the catalogs by hand: write new text in English in code (a Text/
  Button literal, or `String(localized:)` for any String that's displayed), add
  its Spanish to Tools/Localization/es.json and its Brazilian Portuguese
  (você, "Ajustes", "Anotações", "Destaque") to Tools/Localization/pt.json
  (catalog code pt-BR), then run `python3 Tools/Localization/build_catalogs.py`
  (it fails on a missing translation or mismatched %@/%lld). One sentence per string; no English fragments glued
  together. On the Mac, `./Scripts/localization_check.sh` lists anything Xcode
  sees without Spanish.
- English text uses American spelling (Memorize, color, favorite, center).
  Code names keep the old spelling (`.memorise`, `Memorise*` types,
  accessibility ids, defaults keys, What's New ids, the "Memorise" widget
  kind): renaming those would break saved settings and installed widgets.
- People choose the language in Versely's Settings › Language
  (`LanguageSettingsView`: Same as iPhone, English, Español, Português
  (pt-BR)), which writes
  the app's own AppleLanguages (`AppLanguageChoice.saved`, the same value
  the iPhone's Settings › Apps › Versely › Language writes). It applies the
  next time Versely opens, and the screen says so; widgets keep the
  iPhone's language. `AppLanguage.code` is "en", "es" or "pt" (any
  Portuguese iPhone gets the pt-BR screens).
- `BibleBook.name` follows the app's language (`englishName` is fixed);
  the reference parser accepts English, Spanish and Portuguese names
  (`BibleBook.portuguese`, Almeida/NVI), accents optional except "Jó" (Job;
  "Jo" is John). In a Portuguese app Brazilian abbreviations win where they
  clash with English ("Mc" Mark, "Jn" Jonah, "Hb" Hebrews).
  Next to Scripture (reader title and controls, running head, book picker,
  selection, audio, verse images, shares) names follow the Bible's language:
  `ChapterID/PassageReference.description(in: translation.language)`.
- Each Translation has a `language`; narration picks a voice in it. The study
  assistant answers in the app's language (`language` in the request; the
  cache key gets a suffix for non-English).
- Spanish Bible: Reina-Valera 1909 (public domain), downloadable, built from
  open-bibles' USFX with Spanish verse numbering. Scripture is never
  translated or edited; data from Study.sqlite and Topics.sqlite stays English.
- Portuguese Bibles (VRS-3, owner's choice 17 November 2026): the Bíblia
  Livre (BLIVRE, CC BY 4.0 Brasil, eBible.org's USFX through build_bibles.py
  with `usfx_notes`: footnotes and <rq> left out, psalm titles kept;
  22 contractions split in eBible's own file, "d este", kept verbatim and
  reported upstream, Tools/BibleData/blivre, owner 20 November 2026),
  bundled as Genesis/Resources/Bibles/BLIVRE.sqlite (`Translation.bibliaLivre`,
  the package_translation.py build's .sqlite; its catalog row stays for
  older builds), so a Portuguese iPhone starts in it at setup, offline, and
  Premium tools beside every Portuguese YouVersion Bible use it; and the
  YouVersion NVI (NVIPT), NVI 2011, Nova Bíblia Viva (NBVP), Bíblia Livre
  Para Todos (BLT) and O Livro (OL, pt-PT). Rows in
  supabase/catalog/portuguese_bibles.sql, run at release.
  `Translation.openLicence` comes only from `OpenLicence.verified` (by id,
  after reading the licence; a "Creative Commons" mention isn't enough);
  `isFreeToReuse` (public domain or a verified licence allowing commercial
  use and narration, never YouVersion) lets the Bíblia Livre stand in for
  Premium tools. Its `license` (authors, source, February 2018 edition,
  licence, footnotes left out) shows under every chapter and after exported
  passages. A non-English app downloads its language's free Bible in the
  background when missing (`BibleLibrary.languageBible`, from
  refreshCatalog), as setup does.

## Navigation
- iPhone (compact width) shows at most five tabs: Home, Read, Library,
  Explore, Together. Search is a button there (Home, Library) opening
  `SearchSheet`, as in the Bible app; iPad and the open Duo keep the Search
  tab. Don't add tabs without moving something out.
- The reader's side panel (notes, plans, prayer) shows only when the text
  keeps 440 pt beside it (iPad; the open Duo held sideways). Reader controls
  fall back to tighter buttons, then a "More" menu, rather than squeezing.
- Highlights (and the verse read aloud) are drawn by `HighlightLayoutManager`
  (ReaderTextView's TextKit 1 stack) from `.backgroundColor`: one rounded band
  per line, as long as that line's words and as tall as the body text, so the
  page shows between lines. Don't go back to TextKit's whole-line fill.
  The large first letter is laid out at the body size (hidden, with a kern
  for its width) and drawn large by the layout manager from its
  `LargeInitialMark` (`.largeInitial`; the illuminated one over an empty
  placeholder attachment), so it never changes the first line's height;
  a highlight's band runs through it at the line's height, under the letter. Verse paragraphs have a
  fixed line height (min = max = body line height × spacing); the raised
  letter's room goes before the first paragraph
  (`ChapterTextBuilder.openingParagraph`, `LargeInitialMetrics`).
- Word highlights (VRS-20, free): a long press selects the word under the
  finger (`ReaderTextView`: dragging on, or either handle afterwards, takes
  in more words, across verses of one chapter; `WordSelection`, drawn over
  the text without rebuilding it); `selection` then holds those verses so
  every verse action works, and the colors and eraser paint just the words.
  Stored as word positions, never text: `WordHighlight` (verse, the Bible it
  was made in, first/last word; one record per verse; shown only in that
  Bible, while whole-verse highlights follow the reader), synced as
  `word_highlights` (migration 20261130000000, ran 30 November 2026,
  `WordHighlight.syncs`, own push cursor). Words are runs between Unicode
  White_Space, punctuation kept (`WordPositions`; Android `VerseWords`; not Memorize's `VerseWords`); painting trims, splits and
  joins marks (`WordMarks`); both shared with Android through
  fixtures/word_highlights.json. Drawn by `ChapterTextBuilder` as their
  own `.backgroundColor` run over the verse's highlight (footnote markers
  moved past, `shifted`). While words are selected the pages hold still
  (no swipe, curl, edge tap or chapter swipe); a tap ends the selection.
- Reader taps (`ReaderTap`, pure, Swift Testing): a tap on a verse selects
  it; in paged reading the page's very edge (margin + 10
  pt, 32 pt to 15% of the width) turns the page; anything else (running
  head, page number, blank space) toggles the controls. A selection
  survives page turns (edge taps, swipes, into the next chapter); the
  selection bar is one row (`SelectionActionBar`: the three
  most recent colors, `RecentHighlightColors`, then every action as tiles
  that slide sideways); swipe up (or "Swipe up for more") opens the full
  panel, swipe down closes it and, from the row, clears the selection. The
  reference and × sit at the top (`SelectionReferenceBar`). Scroll reading
  keeps the selected verses above the bar (`bottomObstruction`). UI tests use
  `Genesis.tapPageTop` for the controls and `Genesis.tapVerse` to select.
- Two-page spread (free, `ReaderPreferences.twoPageSpread`, on by default;
  while it's on the side panel starts closed, `companionChoice`, until the
  person opens it):
  paged reading shows two pages like an open book when `PageSpread.shows`
  (chosen, reading area ≥ 800 pt and clearly wider than tall, side panel
  closed); otherwise one page. Page Curl uses the middle spine (a pair of
  pages, double-sided); Slide (and Reduce Motion) slides a
  `ReaderSpreadViewController` holding both. Chapters start on a left page
  (a blank right page after an odd count). The spread is part of
  `PageControllerKey`, so switching always builds a fresh controller; never
  change a page controller's spine in place.
- Don't put `.accessibilityIdentifier` on a container whose children have
  their own identifiers (SwiftUI passes it down and replaces theirs).

## Android
- Versely for Android lives in `android/` (Kotlin, Jetpack Compose, Gradle;
  plan in docs/ANDROID_PLAN.md, one release with full parity, Play around
  13 August 2027). Unlike Swift, it builds and tests in the Linux container:
  `cd android && ./gradlew :core:domain:test :app:assembleDebug` (JDK 21,
  Android SDK platform 37.2 in `local.properties`). Every rule above applies
  to it too.
- Modules: `app`, `core:domain` (pure Kotlin rules, JVM tests), `core:bible`
  (the bundled Bibles, read-only, bundled SQLite driver), `core:design`
  (Versely's colours and type). Kotlin types keep the Swift names; package
  `com.genesis.*`; application id `com.seventwenty8studio.versely`
  (proposed, waiting for the owner's yes; it can't change after the first
  upload).
- Shared, never copied: the Bible files are `core:bible`'s assets straight
  from Genesis/Resources/Bibles; book names, aliases and verse counts come
  from supabase/functions/_shared/bibleBooks.json; reference cases from
  fixtures/references.json (one reading on iPhone, Android and the web).
  When a rule changes on iOS, add a shared fixture and run it on Android.
- Journal attachments on Android: files on the device, copied (when the
  person turns it on) to their own Google Drive's hidden app folder
  (`AttachmentTransfers`, `DriveClient`, scope drive.appdata; owner's
  choice, 27 November 2026), rows synced with storage_path "gdrive:<file>";
  iPhone files stay in iCloud and show a note. Setup:
  android/GOOGLE_DRIVE_SETUP.md.
- Handwritten pages on Android (`HandwritingPage`, Text / Handwriting in
  the note editor): Versely Ink drawn directly; pen, pencil, marker,
  eraser (also a pen's eraser end or button), pressure from a stylus,
  Only Draw with a Pen. A page only in PencilKit's data shows a note.
- Premium on Android: `Entitlements.isPremium` = a Premium grant, a Google
  Play subscription (`PlayBilling`: product
  com.7twenty8studio.versely.premium, base plans monthly/yearly, trial as an
  offer; no Family Sharing on Play, so Individual only) or the DEBUG
  switch. Purchases carry the account id (obfuscatedAccountId) and go to
  premium-sync as `playPurchaseToken`; rows are keyed "play:<token>" with
  store 'google_play' (rules in _shared/play.ts, I/O in _shared/playIO.ts).
  `play-notifications` (no-verify-jwt, `?secret=PLAY_RTDN_SECRET`) keeps
  them current. Locked things open `Paywall` (`PremiumScreen`). Push: FCM
  from local.properties `versely.firebase*` (no google-services.json),
  tokens in android_push_tokens, sent by group-notify with
  FIREBASE_SERVICE_ACCOUNT. Setup: android/PLAY_SETUP.md.
- Supporting Versely on Android (VRS-26): `Supporters` (app/supporters;
  rules in core:domain `supporters`): the same four product ids as one-time
  Play products; the app acknowledges the pass and consumes tips, keeps
  their tokens and sends them to `supporter-sync` as `playPurchases` (rows
  keyed "play:<order id>", refunds through play-notifications' voided
  purchases). `SupportVerselyScreen` (Settings › Support Versely,
  `SupportPage.open()` from locked Founders things), seals in group member
  lists, the Founders' icon (activity-alias AppIconFounders) and Leather
  Bound (`LeatherBound` in core:domain, `LeatherBackdrop`: the tall or
  mirrored wide picture by slices, the text on the cream page through
  `leatherPaper`; no candlelight motion yet). `ReaderTheme.available`
  shows Paper for a Premium theme without Premium or Leather Bound without
  the pass.
- Android release: `./Scripts/android_release.sh` (upload key, Maps key in
  android/local.properties; version from project.yml's MARKETING_VERSION,
  build number yyMMddHH); steps in android/PLAY_SETUP.md › 0.
- Word highlights on Android (VRS-20): `WordHighlights.kt` (core:domain,
  the shared fixture), `UserDatabase.wordHighlights`; `VerseText` takes
  the long press and handles through `LocalWordChoosing` (words tagged
  `WORD_TAG` by ChapterAnnotated, the selection drawn behind the text);
  the pager and curl hold still while words are chosen. In scroll reading
  each paragraph is its own Text, so a drag stays in its paragraph.
- Strings: add the resource name and its English (as iOS writes it) to
  Tools/Localization/android_strings.json, its Spanish and Portuguese to
  es.json / pt.json as usual, then run
  `python3 Tools/Localization/build_android_strings.py`; never edit
  res/values*/strings.xml by hand.

## Conventions
- MVVM, composition, one responsibility per type, small view files.
- SwiftUI first; UIKit only for the TextKit reader text and page curl.
- Verses are addressed by `VerseID` (book*1_000_000 + chapter*1_000 + verse).
- Show verse text with `Verse.displayText` / `ScriptureDirection.display` (an
  invisible left-to-right mark when a Latin verse opens with a Hebrew letter,
  as Psalm 119 does in the KJV and ASV; the reader sets the paragraph
  direction instead). Copies, shares, games and the AI keep `plainText`.
- Swift Testing for unit tests of business logic.
- Editors save themselves (VRS-21): notes, prayers and sermon notes use
  `.autosaves(value) { saveDraft() }` (`EditorAutosave`, pure `EditorDraft`):
  2 s after typing pauses and at once when the app leaves the screen,
  stamping updatedAt so it syncs; the draft save never discards an empty
  entry (closing does). Android: `EditorAutosave` (app/journal) with
  core:domain's `EditorDraft`, saving on ON_STOP; the note sheet through
  `ReaderViewModel.saveNoteDraft` (its page too). New editors do the same.
- Motion: use `Motion` (Genesis/DesignSystem/Motion.swift) and its
  transitions (`.rise`, `.drop`, `.nextCard`): strong ease-out, under 0.3 s
  for everyday UI, exits faster than entrances, small offsets rather than
  edge-to-edge moves, never `.easeIn` or a bare `withAnimation` for UI;
  check Reduce Motion (fade instead of move). The motion skills are in
  .claude/skills (review-animations to check a change).
- Muted colours only; themes live in `ReaderTheme`. Every List/Form wraps its
  content in `ThemedRows { }` so rows take the theme's surface colour
  (otherwise they stay system white), plus `.themedScreen()` on the list.
