import SwiftData
import SwiftUI
import TipKit
import UIKit

/// The heart of the app: distraction-free reading with controls that appear
/// on tap. On wide screens (iPad, iPhone Duo open) a companion panel sits
/// beside the text for notes, cross references and search.
struct ReaderView: View {
    @Environment(ReaderViewModel.self) private var reader
    @Environment(EntitlementService.self) private var entitlements
    @Environment(\.wordStudy) private var wordStudy
    @Environment(ReaderSettings.self) private var settings
    @Environment(AudioPlayerService.self) private var audio
    @Environment(AmbientSoundService.self) private var ambient
    @Environment(FeaturePreferences.self) private var features
    @Environment(\.modelContext) private var modelContext
    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    @State private var sheet: ReaderSheet?
    /// Low Power Mode: the scene themes hold still.
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    /// The one-time note on first reading a YouVersion Bible.
    @State private var showsYouVersionNote = false
    @AppStorage("youVersion.noteShown") private var youVersionNoteShown = false
    /// "Added to Memorise", shown briefly.
    @State private var confirmation: String?
    /// The selection bar's height above the bottom edge (scroll reading keeps the selection above it).
    @State private var selectionBarHeight: CGFloat = 0
    /// The side panel, once the person opens or closes it. Until then it
    /// starts closed while the two-page spread is on (so a wide screen
    /// shows the open book) and open otherwise.
    @State private var companionChoice: Bool?
    private var showsCompanion: Bool { companionChoice ?? !preferences.twoPageSpread }
    @State private var companionMode: CompanionPanel.Mode = .notes
    /// Read from the window once it exists; nil until then so text is laid
    /// out once with the right insets rather than twice.
    @State private var windowSafeArea: UIEdgeInsets?
    /// The reading surface's size as last laid out, and the window size it
    /// was measured in. Pages are laid out for this size, which changes only
    /// when the window turns or is resized or the surface's width changes:
    /// on iPad, hiding the status bar and tab bar also nudges the surface's
    /// height, and following that re-paginated (and briefly blanked) the
    /// page on every tap.
    @State private var stableSurfaceSize: CGSize?
    /// The surface size once it has stopped changing for a moment: the page
    /// controller is built afresh for each one (not for every frame while
    /// an iPhone Duo opens).
    @State private var settledSurfaceSize: CGSize?
    @State private var measuredWindowSize: CGSize = .zero
    @FocusState private var isFocused: Bool

    /// The reader's whole width, side panel included.
    @State private var surfaceWidth: CGFloat = 0

    /// The side panel sits beside the text only when the text keeps a
    /// comfortable width: iPad, and the open iPhone Duo held sideways. Held
    /// upright (669 pt) the Duo reads full width, as a phone does.
    private var isWide: Bool {
        horizontalSizeClass == .regular && surfaceWidth >= Self.companionWidth + Self.minimumReadingWidth
    }
    private static let companionWidth: CGFloat = 360
    private static let minimumReadingWidth: CGFloat = 440
    private var preferences: ReaderPreferences { settings.preferences }

    var body: some View {
        HStack(spacing: 0) {
            if isWide && showsCompanion && preferences.leftHanded {
                companion
                Divider()
            }
            readingSurface
            if isWide && showsCompanion && !preferences.leftHanded {
                Divider()
                companion
            }
        }
        .background(palette.background.ignoresSafeArea())
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { surfaceWidth = $0 }
        .toolbarVisibility(reader.showsControls && !reader.isSelecting ? .visible : .hidden, for: .tabBar)
        .statusBarHidden(!reader.showsControls)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: reader.showsControls)
        .animation(reduceMotion ? nil : Motion.easeOut(0.18), value: reader.isSelecting)
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: DispatchQueue.main)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .sheet(item: $sheet) { sheet in
            sheetContent(sheet)
        }
        .sheet(item: Binding(get: { reader.shownFootnote }, set: { reader.shownFootnote = $0 })) { note in
            FootnoteSheet(footnote: note, translation: reader.translation)
        }
        // Once, the first time a YouVersion Platform Bible is read here:
        // what it isn't used for (our agreement keeps it out of paid
        // features). Its card in the library says the same beforehand.
        .task(id: reader.translation.id) {
            // Let a closing Bible picker finish first.
            try? await Task.sleep(for: .milliseconds(700))
            explainYouVersionBible()
        }
        .alert(String(localized: "About this Bible"), isPresented: $showsYouVersionNote) {
            Button(String(localized: "OK")) { youVersionNoteShown = true }
        } message: {
            Text(String(localized: "\(reader.translation.abbreviation) is free to read, always. Listening isn't available for it, and Premium tools such as Memorize use the \(reader.library.premiumToolsBibleName(for: reader.translation)) instead."))
        }
        .onAppear {
            windowSafeArea = DeviceScreen.safeAreaInsets
            reader.modelContext = modelContext
            // Highlights or notes may have changed in the Library tab.
            reader.notesDidChange()
            isFocused = true
        }
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .tracksReadingTime()
        .onChange(of: reader.isSelecting) { _, selecting in
            if selecting { GenesisTips.highlight.invalidate(reason: .actionPerformed) }
        }
        .onKeyPress(.rightArrow) { turnPage(forward: true) }
        .onKeyPress(.leftArrow) { turnPage(forward: false) }
        .onKeyPress(.space) { turnPage(forward: true) }
        .onKeyPress(.escape) {
            reader.clearSelection()
            return .handled
        }
    }

    // MARK: Reading surface

    private var readingSurface: some View {
        GeometryReader { proxy in
            let layout = ReaderLayout(
                size: stableSurfaceSize ?? proxy.size,
                safeArea: readerSafeArea,
                style: ReaderStyle(
                    preferences: preferences,
                    // Night reading may read in Night or Starlight instead.
                    theme: settings.effectiveTheme(for: colorScheme, premium: allowsPremiumLook),
                    contentSizeCategory: UIContentSizeCategory(dynamicTypeSize),
                    differentiatesWithoutColor: differentiateWithoutColor,
                    bibleLanguage: reader.translation.language,
                    allowsPremiumLook: allowsPremiumLook
                ),
                margins: preferences.margins
            )
            ZStack {
                // Forest, Ocean and Hearth read over their scene, the
                // others over the theme's colour.
                if let scene = layout.style.theme.scene {
                    // The live size: the scene always fills the whole
                    // reading area, even while the pages' size is settling.
                    sceneBackdrop(scene, layout: layout, size: proxy.size)
                } else {
                    palette.background
                }
                if windowSafeArea != nil {
                    textView(layout: layout)
                        .accessibilityAction(named: "Next page") { _ = turnPage(forward: true) }
                        .accessibilityAction(named: "Previous page") { _ = turnPage(forward: false) }
                        .accessibilityAction(named: "Show controls") { reader.showsControls = true }
                }
                // Scrolling over Ocean's swells or Hearth's fire, the words
                // pass behind them (pages simply end above them).
                if let scene = layout.style.theme.scene, layout.sceneFootRoom > 0, !textStaysInPlace {
                    sceneBackdrop(scene, layout: layout, size: proxy.size)
                        .mask { sceneFootMask(layout) }
                }

                confirmationBanner
                ChapterMomentOverlay(place: .reader, topInset: readerSafeArea.top)

                // With Reduce Motion these calm down rather than disappear:
                // a painted still for the seasons, a gentle fade for the stars.
                if let season = layout.style.theme.season, preferences.seasonalEffects {
                    SeasonalEffectView(season: season, reduceMotion: reduceMotion)
                        .id(season)
                }

                if layout.style.theme.hasStars {
                    StarlightSkyView(textInsets: starlightTextArea(layout), skyBand: starlightSkyBand(layout), reduceMotion: reduceMotion)
                }

                if reader.isSelecting {
                    SelectionActionBar(
                        onImage: imageForSelection,
                        onNote: openNoteForSelection,
                        onCrossReferences: showCrossReferencesForSelection,
                        onExplain: explainSelection,
                        onMemorise: memoriseAction,
                        onWordStudy: wordStudyAction,
                        onPray: prayAction,
                        onStudy: studyResourcesAction
                    )
                    .padding(.bottom, readerSafeArea.bottom + 8)
                    // Scroll reading keeps the selected verses above it.
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { selectionBarHeight = $0 }
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .transition(.rise)
                }
            }
        }
        .ignoresSafeArea()
        // The controls live in an overlay that respects the *live* safe area,
        // so they always clear the status bar, Dynamic Island and camera
        // cut-outs (the iPhone Duo's camera sits in a corner), whichever of
        // those is showing right now.
        .overlay {
            GeometryReader { overlay in
                if reader.showsControls && !reader.isSelecting {
                    ReaderControls(
                        showsCompanionToggle: isWide,
                        onChapterPicker: { sheet = .chapterPicker },
                        onSettings: { sheet = .settings },
                        onStudy: studyChapter,
                        onListen: listen,
                        onMoreBibles: { sheet = .bibles },
                        onToggleCompanion: { companionChoice = !showsCompanion },
                        onPremium: { sheet = .premium($0) }
                    )
                    // At least a little below the live safe area, and never
                    // higher than the stable position (which on iPad clears
                    // the floating tab bar).
                    .padding(.top, max(4, readerSafeArea.top + controlsTopClearance - overlay.safeAreaInsets.top))
                    .frame(maxHeight: .infinity, alignment: .top)
                    .transition(.opacity)
                }
                if reader.isSelecting {
                    // The reference and × at the top, where the controls
                    // were, so the bar along the bottom stays one row.
                    SelectionReferenceBar()
                        .padding(.top, max(4, readerSafeArea.top + controlsTopClearance - overlay.safeAreaInsets.top))
                        .frame(maxHeight: .infinity, alignment: .top)
                        .transition(.opacity)
                }
                if reader.showsControls && !reader.isSelecting && !audio.isActive && !ambient.showsControls {
                    TipView(GenesisTips.highlight)
                        .tipBackground(palette.surface)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 12)
                        .frame(maxWidth: 520)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                }
                bottomBar
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
            surfaceDidResize(to: size)
        }
        .task(id: stableSurfaceSize) {
            // Settled once it's been still for a moment (the first time at once).
            if settledSurfaceSize != nil {
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
            }
            settledSurfaceSize = stableSurfaceSize
        }
        .onChange(of: reader.showsControls) {
            // Some screens report a smaller top inset while the status bar is
            // hidden. If a larger one shows up, keep the text clear of it too
            // (grow only, so the page doesn't reflow every time controls toggle).
            let live = DeviceScreen.safeAreaInsets
            if let current = windowSafeArea, live.top > current.top {
                var grown = current
                grown.top = live.top
                windowSafeArea = grown
            }
        }
    }

    @ViewBuilder
    private func textView(layout: ReaderLayout) -> some View {
        if let secondary = reader.parallelTranslation {
            ParallelChapterView(
                chapterID: reader.chapterID,
                primary: reader.translation,
                secondary: secondary,
                topInset: layout.safeArea.top + 64,
                bottomInset: layout.safeArea.bottom + 60
            )
        } else if showsOriginal, let wordStudy {
            OriginalParallelView(
                chapterID: reader.chapterID,
                translation: reader.translation,
                map: OriginalVersification.parallelMap(for: reader.translation),
                greek: OriginalSource.parallelGreek(for: reader.translation),
                wordStudy: wordStudy,
                topInset: layout.safeArea.top + 64,
                bottomInset: layout.safeArea.bottom + 60
            )
        } else if preferences.readingMode == .page {
            let turn = pageTurn(for: layout.style.theme)
            // Two pages like an open book, only with room for both and the
            // side panel closed. Judged on the settled size, like the key below.
            let spread = showsSpread(layout)
            // Leather Bound: the pages live on the book's cream page, so a
            // curl lifts only the page and a slide stays inside the book.
            let book = leatherBook(layout)
            PagedReaderView(
                viewModel: reader,
                layout: book.map(layout.insideBook) ?? layout,
                pageTurn: turn,
                spread: spread,
                leftHanded: preferences.leftHanded,
                navigationToken: reader.navigationToken,
                decorationsVersion: reader.decorationsVersion,
                translationID: reader.translation.id,
                pageTurnToken: reader.pageTurnToken,
                // The running head and page count make way for the controls
                // and tab bar, which would otherwise sit on top of them.
                hidesPageChrome: reader.showsControls && !reader.isSelecting,
                pageTurnSound: preferences.pageTurnSound,
                pageTurnHaptic: preferences.pageTurnHaptic,
                pageTurnVolume: preferences.pageTurnVolume,
                pageTurnHapticStrength: preferences.pageTurnHapticStrength,
                sceneMoves: preferences.seasonalEffects && !reduceMotion && !lowPower,
                wordSelection: reader.wordSelection
            )
            // The transition style can only be set when the controller is
            // created. Any new size (turning the device, an iPhone Duo
            // opening or folding, the side panel) builds it afresh too: a
            // page curl controller can otherwise keep a page laid out for
            // the old shape, or show nothing at all after the Duo opens.
            // One page or two is set when it's created too (the spine).
            .padding(Self.paperPadding(book))
            .id(PageControllerKey(turn: turn, spread: spread, width: Int((settledSurfaceSize?.width ?? 0).rounded()), height: Int((settledSurfaceSize?.height ?? 0).rounded())))
        } else {
            // Leather Bound: the words scroll only across the book's page.
            let book = leatherBook(layout)
            ScrollReaderView(
                viewModel: reader,
                layout: book.map(layout.insideBook) ?? layout,
                navigationToken: reader.navigationToken,
                decorationsVersion: reader.decorationsVersion,
                translationID: reader.translation.id,
                chapterID: reader.chapterID,
                bottomObstruction: reader.isSelecting ? max(0, selectionBarHeight - (book?.insets.bottom ?? 0)) : 0,
                wordSelection: reader.wordSelection
            )
            .padding(Self.paperPadding(book))
        }
    }

    /// The room around Leather Bound's cream page (none for other themes).
    private static func paperPadding(_ book: LeatherBound.Book?) -> EdgeInsets {
        guard let insets = book?.insets else { return EdgeInsets() }
        return EdgeInsets(top: insets.top, leading: insets.left, bottom: insets.bottom, trailing: insets.right)
    }

    /// Re-measures only for a real change of shape (rotation, a resized
    /// window, the side panel opening or closing), never for bars showing or
    /// hiding, so the page doesn't reflow when the controls toggle.
    private func surfaceDidResize(to size: CGSize) {
        let window = DeviceScreen.windowSize
        let stable = stableSurfaceSize ?? .zero
        // Opening an iPhone Duo moves the app to the larger screen. The
        // window can take its new size first and the surface follow in two
        // steps (the new width, then the new height), so a height change
        // far bigger than any bar (they nudge it by a few percent) is a new
        // shape too. Otherwise the pages stayed laid out for the half-made
        // surface, with no room for any text.
        let heightChanged = abs(stable.height - size.height) > max(size.height, 1) * 0.2
        let reshaped = stableSurfaceSize == nil
            || window != measuredWindowSize
            || abs(stable.width - size.width) > 0.5
            || heightChanged
        guard reshaped else { return }
        measuredWindowSize = window
        stableSurfaceSize = size
        // Rotation changes which edges have insets.
        windowSafeArea = DeviceScreen.safeAreaInsets
    }

    /// On iPad the tab bar floats at the top of the screen, so the reader's
    /// controls sit below it rather than underneath it.
    private var controlsTopClearance: CGFloat {
        UIDevice.current.userInterfaceIdiom == .pad ? 64 : 4
    }

    /// Stable insets from the window, so text doesn't reflow as bars show and hide.
    private var readerSafeArea: UIEdgeInsets {
        let insets = windowSafeArea ?? .zero
        // Next to the companion panel only the outer edge needs side insets.
        return isWide && showsCompanion ? UIEdgeInsets(top: insets.top, left: 0, bottom: insets.bottom, right: 0) : insets
    }

    private var companion: some View {
        CompanionPanel(mode: $companionMode)
            .frame(width: Self.companionWidth)
            .background(palette.surface.ignoresSafeArea())
    }

    // MARK: Actions

    private func turnPage(forward: Bool) -> KeyPress.Result {
        if preferences.readingMode == .page {
            reader.requestPageTurn(forward: forward)
        } else if forward {
            reader.goToNextChapter()
        } else {
            reader.goToPreviousChapter()
        }
        return .handled
    }

    private func openNoteForSelection() {
        if let note = reader.makeNoteForSelection() {
            sheet = .note(note)
        }
    }

    /// Listen from the top of this page, or play/pause if this chapter is playing.
    private func listen() {
        GenesisTips.listen.invalidate(reason: .actionPerformed)
        if audio.isActive, audio.chapter == reader.chapterID {
            audio.togglePlayback()
            return
        }
        let verse = reader.focusVerse
        let start = verse.chapterID == reader.chapterID && verse.verse > 1 ? verse : nil
        audio.play(reader.chapterID, from: start)
    }

    /// "Added to Memorise", briefly, near the top.
    @ViewBuilder
    private var confirmationBanner: some View {
        if let confirmation {
            Label(confirmation, systemImage: "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.text)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .glassEffect(.regular, in: Capsule())
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.top, readerSafeArea.top + 70)
                .transition(reduceMotion ? .opacity : .drop)
                .accessibilityIdentifier("reader.confirmation")
                .zIndex(2)
        }
    }

    /// The listening bar, or the ambient sounds bar, at the bottom of the reader.
    @ViewBuilder
    private var bottomBar: some View {
        if reader.showsControls && !reader.isSelecting {
            if audio.isActive && features.isOn(.listen) {
                AudioMiniPlayer(onSettings: { sheet = .audio }, onAmbient: ambientAction)
                    .padding(.bottom, 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .transition(.rise)
            } else if ambient.showsControls && features.isOn(.ambientSounds) {
                AmbientMiniBar(onOpen: { openAmbient() })
                    .padding(.bottom, 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .transition(.rise)
            }
        }
    }

    /// Two pages of text side by side (`PageSpread.shows`), judged on the
    /// settled size like the page controller's key.
    private func showsSpread(_ layout: ReaderLayout) -> Bool {
        textStaysInPlace && PageSpread.shows(
            enabled: preferences.twoPageSpread,
            size: settledSurfaceSize ?? layout.size,
            sidePanelShown: isWide && showsCompanion
        )
    }

    /// Leather Bound on the reading area, while one Bible is read (paged or
    /// scrolling): the pages are laid out on its cream page only.
    private func leatherBook(_ layout: ReaderLayout) -> LeatherBound.Book? {
        guard layout.style.theme.scene == .leather, reader.parallelTranslation == nil, !showsOriginal else { return nil }
        return LeatherBound.book(in: layout.size, safeTop: layout.safeArea.top, safeBottom: layout.safeArea.bottom, openBook: showsSpread(layout))
    }

    /// Whether text only ever sits inside the page's text area: in paged
    /// reading (one Bible) nothing scrolls through the margins above it.
    private var textStaysInPlace: Bool {
        preferences.readingMode == .page && reader.parallelTranslation == nil && !showsOriginal
    }

    /// Where Starlight keeps clear of the words: the text area when pages
    /// hold still; otherwise the whole height between the side margins.
    private func starlightTextArea(_ layout: ReaderLayout) -> UIEdgeInsets {
        var insets = layout.textInsets
        if !textStaysInPlace {
            insets.top = 0
            insets.bottom = 0
        }
        return insets
    }

    /// The band above the running head where shooting stars may pass (none
    /// when text scrolls through it).
    private func starlightSkyBand(_ layout: ReaderLayout) -> CGFloat {
        textStaysInPlace ? layout.safeArea.top + 6 : 0
    }

    /// The scene behind the words in Forest, Ocean and Hearth.
    private func sceneBackdrop(_ scene: ThemeScene, layout: ReaderLayout, size: CGSize) -> some View {
        ThemeSceneView(
            scene: scene,
            // Leather Bound is laid out on the reading area the pages are
            // (`layout.size`), so the book behind them, the paper they sit
            // on and the still painted on them while one turns all match
            // to the point; the live size can differ a little.
            size: scene == .leather ? layout.size : size,
            safeBottom: layout.safeArea.bottom,
            safeTop: layout.safeArea.top,
            textBottom: layout.size.height - layout.textInsets.bottom,
            animates: preferences.seasonalEffects,
            reduceMotion: reduceMotion,
            lowPower: lowPower,
            openBook: showsSpread(layout)
        )
        .id(scene)
    }

    /// The scene's foot (swells, fire) drawn again over scrolling text,
    /// feathered in where the page would have ended.
    private func sceneFootMask(_ layout: ReaderLayout) -> some View {
        let height = max(1, layout.size.height)
        let end = (height - layout.textInsets.bottom + 8) / height
        let start = max(0, end - 40 / height)
        return LinearGradient(
            stops: [.init(color: .black.opacity(0), location: start), .init(color: .black, location: min(1, end))],
            startPoint: .top, endPoint: .bottom
        )
    }

    /// The page turn: the chosen one, but a slide with Reduce Motion. Over
    /// a scene (Forest, Ocean, Hearth) the live scene shows through clear
    /// pages either way; a curl paints them with the scene's still
    /// (`SceneStill`) only while a page turns.
    private func pageTurn(for theme: ReaderTheme) -> PageTurnStyle {
        if reduceMotion { return .slide }
        return preferences.pageTurn
    }

    /// Premium typefaces and illuminated letters (plain/New York without Premium).
    private var allowsPremiumLook: Bool {
        entitlements.allows(.premiumThemes)
    }

    /// The Hebrew and Greek beside the Bible being read, when chosen as the
    /// parallel Bible and the word data lines up with it.
    private var showsOriginal: Bool {
        reader.readsOriginalInParallel && features.isOn(.wordStudy) && wordStudy != nil
    }

    /// Word Study in the selection bar. The word data follows the KJV's verse
    /// numbering: English Bibles share it, and the Reina-Valera's differences
    /// are lined up by `OriginalVersification`.
    private var wordStudyAction: (() -> Void)? {
        guard features.isOn(.wordStudy), wordStudy != nil,
              reader.translation.language == "en" || OriginalVersification.map(for: reader.translation.id) != nil else { return nil }
        return { studyWordsForSelection() }
    }

    /// Memorise in the selection bar, when Memorise is switched on.
    private var memoriseAction: (() -> Void)? {
        guard features.isOn(.memorise) else { return nil }
        return { memoriseSelection() }
    }

    /// "Pray" in the selection bar, when the prayer journal is switched on.
    private var prayAction: (() -> Void)? {
        guard features.isOn(.prayer) else { return nil }
        return { prayWithSelection() }
    }

    /// "Study" in the selection bar: downloaded notes and commentaries on
    /// the first selected verse, when the Study Library is switched on.
    private var studyResourcesAction: (() -> Void)? {
        guard features.isOn(.studyLibrary) else { return nil }
        return {
            guard let verse = reader.selection.min() else { return }
            reader.clearSelection()
            sheet = .resources(verse)
        }
    }

    /// Ambient sounds from the listening bar, when switched on.
    private var ambientAction: (() -> Void)? {
        guard features.isOn(.ambientSounds) else { return nil }
        return { openAmbient() }
    }

    /// A new prayer holding the selected verses (ids only), opened to write.
    private func prayWithSelection() {
        guard let passage = PrayerPassage(selection: reader.selection) else { return }
        let prayer = StudyStore(context: modelContext).createPrayer(passages: [passage])
        reader.clearSelection()
        sheet = .prayer(prayer)
    }

    /// Adds the selected verses to Memorise (Premium).
    private func explainYouVersionBible() {
        guard reader.translation.isYouVersion, !youVersionNoteShown, sheet == nil, !showsYouVersionNote,
              !UITestingOptions.current.isEnabled else { return }
        showsYouVersionNote = true
    }

    private func memoriseSelection() {
        guard entitlements.allows(.memorise) else {
            sheet = .premium(.memorise)
            return
        }
        guard let first = reader.selection.min(), let last = reader.selection.max() else { return }
        // One chapter, at most 15 verses.
        let sameChapter = last.chapterID == first.chapterID ? last : first
        let end = sameChapter.verse - first.verse < MemoriseSuggestions.maximumVerses
            ? sameChapter
            : VerseID(book: first.book, chapter: first.chapter, verse: first.verse + MemoriseSuggestions.maximumVerses - 1)
        StudyStore(context: modelContext).memorise(from: first, through: end, translationID: (reader.library.chosenMemoriseTranslation ?? reader.library.premiumToolsTranslation(for: reader.translation)).id)
        reader.clearSelection()
        let message = String(localized: "Added to Memorize")
        withAnimation(Motion.change(reduceMotion: reduceMotion)) { confirmation = message }
        UIAccessibility.post(notification: .announcement, argument: message)
        Task {
            try? await Task.sleep(for: .seconds(2))
            withAnimation(Motion.exit) { confirmation = nil }
        }
    }

    /// Ambient sounds are Premium.
    private func openAmbient() {
        sheet = entitlements.allows(.ambientSounds) ? .ambient : .premium(.ambientSounds)
    }

    /// The whole chapter being read.
    private func studyChapter() {
        let chapter = reader.chapterID
        let last = (try? reader.library.current.chapter(chapter))?.verses.last?.id.verse ?? 1
        sheet = .study(StudyPassage(chapter: chapter, lastVerse: last), .summarize)
    }

    /// The Hebrew or Greek and the commentary for the first selected verse.
    private func studyWordsForSelection() {
        guard let verse = reader.selection.min() else { return }
        reader.clearSelection()
        sheet = .wordStudy(verse)
    }

    /// The selected verses (kept within one book).
    private func explainSelection() {
        guard let first = reader.selection.min(), let last = reader.selection.max() else { return }
        let end = last.book == first.book ? last : first
        reader.clearSelection()
        sheet = .study(StudyPassage(start: first, end: end), .explain)
    }

    /// A verse image of the selected verses (verbatim from the database).
    private func imageForSelection() {
        guard let reference = reader.selectedReference else { return }
        let text = reader.selectedVerses.map(\.plainText).joined(separator: " ")
        guard !text.isEmpty else { return }
        reader.clearSelection()
        sheet = .verseImage(VerseCard(text: text, reference: reference.description(in: reader.translation.language), translation: reader.translation.name))
    }

    private func showCrossReferencesForSelection() {
        guard let verse = reader.selection.min() else { return }
        if isWide {
            reader.studyVerse = verse
            companionMode = .crossReferences
            companionChoice = true
            reader.clearSelection()
        } else {
            sheet = .crossReferences(verse)
        }
    }

    @ViewBuilder
    private func sheetContent(_ sheet: ReaderSheet) -> some View {
        switch sheet {
        case let .verseImage(card):
            VerseImageView(card: card)
        case let .wordStudy(verse):
            VerseStudyView(verse: verse)
        case let .resources(verse):
            VerseResourcesView(verse: verse) { target in
                reader.open(target)
                self.sheet = nil
            }
        case .chapterPicker:
            ChapterPickerView { chapter in
                reader.open(chapter)
                self.sheet = nil
            }
        case .settings:
            ReaderSettingsSheet()
                // With accessibility text sizes a half-height sheet hides most
                // options, so open it full height.
                .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        case let .note(note):
            NavigationStack {
                NoteEditorView(note: note)
            }
            .onDisappear { reader.notesDidChange() }
        case let .prayer(prayer):
            NavigationStack {
                PrayerEditorView(prayer: prayer)
            }
        case let .premium(feature):
            PremiumView(highlighted: feature)
        case let .study(passage, action):
            // Explaining a selection was asked for; a whole chapter waits for a tap
            // unless Premium, so a free account's daily answers aren't spent by accident.
            StudyAssistantView(passage: passage, initialAction: action, autoLoads: action == .explain || entitlements.allows(.advancedAI))
        case .bibles:
            BibleDownloadsView()
        case .audio:
            AudioSettingsView()
                .presentationDetents([.medium, .large])
        case .ambient:
            AmbientSoundsSheet()
                .presentationDetents([.medium, .large])
        case let .crossReferences(verse):
            NavigationStack {
                CrossReferencesView(verse: verse) { target in
                    reader.open(target)
                    self.sheet = nil
                }
            }
            .presentationDetents([.medium, .large])
        }
    }
}

enum ReaderSheet: Identifiable {
    case chapterPicker
    case settings
    case note(Note)
    case prayer(Prayer)
    case crossReferences(VerseID)
    case premium(PremiumFeature)
    case study(StudyPassage, StudyAction)
    case audio
    case ambient
    case bibles
    case verseImage(VerseCard)
    case wordStudy(VerseID)
    case resources(VerseID)

    var id: String {
        switch self {
        case let .verseImage(card): "image-\(card.id)"
        case .chapterPicker: "chapters"
        case .settings: "settings"
        case .audio: "audio"
        case .ambient: "ambient"
        case .bibles: "bibles"
        case let .note(note): "note-\(note.id)"
        case let .prayer(prayer): "prayer-\(prayer.id)"
        case let .crossReferences(verse): "xref-\(verse.rawValue)"
        case let .wordStudy(verse): "words-\(verse.rawValue)"
        case let .resources(verse): "resources-\(verse.rawValue)"
        case let .premium(feature): "premium-\(feature.rawValue)"
        case let .study(passage, action): "study-\(passage.start.rawValue)-\(passage.end.rawValue)-\(action.rawValue)"
        }
    }
}

/// Identity of the page view controller: rebuilt when the page turn style or
/// the orientation changes.
private struct PageControllerKey: Hashable {
    let turn: PageTurnStyle
    let spread: Bool
    let width: Int
    let height: Int
}
