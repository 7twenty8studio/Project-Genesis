import UIKit

/// What happened when the person touched the text.
enum ReaderTextEvent {
    /// A tap; `location` is in the text view's coordinates, `verse` is the verse under it.
    case tap(location: CGPoint, bounds: CGRect, verse: VerseID?)
    /// A long press on a verse with no words to select there.
    case longPress(verse: VerseID)
    /// Words chosen with a long press and the handles (`WordSelection`):
    /// `finished` once the finger lifts.
    case words(WordSelection, finished: Bool)
    /// A tap on a footnote marker: the note, shown apart from the text.
    case footnote(text: String, verse: VerseID?)
    /// A tap on the publisher's copyright notice, which links to its website.
    case link(URL)
}

/// Displays reader text with TextKit 1 (matching `Paginator`) and reports taps
/// and long presses with the verse under the finger.
///
/// A long press selects the word under the finger, as on iPhone, and
/// dragging on (or dragging either handle afterwards) takes in more words,
/// across verses. The selection is drawn over the text here (`wordLayer`)
/// rather than rebuilt into it, so it follows the finger at once.
final class ReaderTextView: UITextView {
    var onEvent: ((ReaderTextEvent) -> Void)?

    /// The words this view shows, by verse, in its own text's offsets
    /// (`BuiltChapter.words(onPage:)`).
    var words: [VerseID: [WordSlot]] = [:] {
        didSet {
            var all: [(VerseID, WordSlot)] = []
            for (verse, slots) in words {
                for slot in slots { all.append((verse, slot)) }
            }
            orderedWords = all.sorted { $0.1.range.location < $1.1.range.location }
            drawWordSelection()
        }
    }

    /// The words selected (and shown here, with handles at the ends this
    /// view holds).
    var wordSelection: WordSelection? {
        didSet { if wordSelection != oldValue { drawWordSelection() } }
    }

    /// True while a finger is choosing words (a long press being dragged,
    /// or a handle), so the reader keeps its page still.
    private(set) var isChoosingWords = false

    private var orderedWords: [(VerseID, WordSlot)] = []
    private let wordLayer = CAShapeLayer()
    private let startHandle = CAShapeLayer()
    private let endHandle = CAShapeLayer()
    /// Where each handle's knob is, in this view's coordinates.
    private var handleKnobs: (start: CGPoint?, end: CGPoint?) = (nil, nil)
    private var handlePan: UIPanGestureRecognizer?

    /// Layout managers don't retain their text storage, so the view keeps it.
    private let ownedStorage: NSTextStorage

    init(scrollable: Bool) {
        // Build an explicit TextKit 1 stack so layout matches `Paginator` exactly.
        let storage = NSTextStorage()
        let layout = HighlightLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        container.heightTracksTextView = !scrollable
        layout.addTextContainer(container)
        ownedStorage = storage
        super.init(frame: .zero, textContainer: container)
        isEditable = false
        isSelectable = false
        isScrollEnabled = scrollable
        backgroundColor = .clear
        textContainerInset = .zero
        textContainer.lineFragmentPadding = 0
        adjustsFontForContentSizeCategory = false
        showsVerticalScrollIndicator = scrollable
        alwaysBounceVertical = scrollable
        contentInsetAdjustmentBehavior = .never
        accessibilityTraits.insert(.staticText)

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        let press = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        press.minimumPressDuration = 0.35
        // A long press keeps going as the finger moves, taking in more words.
        press.allowableMovement = 12
        tap.require(toFail: press)
        addGestureRecognizer(tap)
        addGestureRecognizer(press)

        // Dragging a handle: it only starts on one (`gestureRecognizerShouldBegin`).
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleHandlePan(_:)))
        pan.maximumNumberOfTouches = 1
        addGestureRecognizer(pan)
        handlePan = pan
        // Scrolling waits for a handle drag to fail, so a drag on a handle
        // moves the handle, never the text.
        panGestureRecognizer.require(toFail: pan)

        // Behind the text (the text's own view sits above sublayers at 0).
        wordLayer.fillColor = UIColor.clear.cgColor
        layer.insertSublayer(wordLayer, at: 0)
        for handle in [startHandle, endHandle] {
            handle.isHidden = true
            layer.addSublayer(handle)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// The verse drawn at a point, if any.
    func verse(at point: CGPoint) -> VerseID? {
        guard textStorage.length > 0 else { return nil }
        let location = CGPoint(x: point.x - textContainerInset.left, y: point.y - textContainerInset.top)
        let glyphIndex = layoutManager.glyphIndex(for: location, in: textContainer)
        // Ignore taps in empty space beyond the end of a line.
        let glyphRect = layoutManager.boundingRect(forGlyphRange: NSRange(location: glyphIndex, length: 1), in: textContainer)
        guard glyphRect.insetBy(dx: -12, dy: -6).contains(location) else { return nil }
        let characterIndex = layoutManager.characterIndexForGlyph(at: glyphIndex)
        guard characterIndex < textStorage.length,
              let raw = textStorage.attribute(.verseID, at: characterIndex, effectiveRange: nil) as? Int else { return nil }
        return VerseID(rawValue: raw)
    }

    /// The first verse whose text is visible, for remembering the position.
    func firstVisibleVerse() -> VerseID? {
        guard textStorage.length > 0 else { return nil }
        let top = CGPoint(x: bounds.midX - textContainerInset.left, y: contentOffset.y + contentInset.top - textContainerInset.top + 4)
        let glyphIndex = layoutManager.glyphIndex(for: top, in: textContainer)
        var index = layoutManager.characterIndexForGlyph(at: glyphIndex)
        while index < textStorage.length {
            var range = NSRange()
            if let raw = textStorage.attribute(.verseID, at: index, effectiveRange: &range) as? Int {
                return VerseID(rawValue: raw)
            }
            index = NSMaxRange(range)
        }
        return nil
    }

    /// Vertical position of a character offset, for scrolling to a verse.
    func yOffset(ofCharacter offset: Int) -> CGFloat {
        guard offset < textStorage.length else { return 0 }
        let glyphRange = layoutManager.glyphRange(forCharacterRange: NSRange(location: offset, length: 1), actualCharacterRange: nil)
        return layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer).minY + textContainerInset.top
    }

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        let location = recognizer.location(in: self)
        if let marked = markedItem(at: location) {
            onEvent?(marked)
            return
        }
        onEvent?(.tap(location: location, bounds: bounds, verse: verse(at: location)))
    }

    /// A footnote marker or the publisher link under (or right beside) the
    /// finger: markers are small, so the characters on either side count too.
    private func markedItem(at point: CGPoint) -> ReaderTextEvent? {
        guard textStorage.length > 0 else { return nil }
        let location = CGPoint(x: point.x - textContainerInset.left, y: point.y - textContainerInset.top)
        let glyphIndex = layoutManager.glyphIndex(for: location, in: textContainer)
        let glyphRect = layoutManager.boundingRect(forGlyphRange: NSRange(location: glyphIndex, length: 1), in: textContainer)
        guard glyphRect.insetBy(dx: -12, dy: -6).contains(location) else { return nil }
        let index = layoutManager.characterIndexForGlyph(at: glyphIndex)
        for candidate in [index, index - 1, index + 1] where candidate >= 0 && candidate < textStorage.length {
            if let note = textStorage.attribute(.footnoteText, at: candidate, effectiveRange: nil) as? String {
                let verse = (textStorage.attribute(.verseID, at: candidate, effectiveRange: nil) as? Int).map { VerseID(rawValue: $0) }
                return .footnote(text: note, verse: verse)
            }
        }
        if index < textStorage.length, let url = textStorage.attribute(.publisherLink, at: index, effectiveRange: nil) as? URL {
            return .link(url)
        }
        return nil
    }

    @objc private func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
        let location = recognizer.location(in: self)
        switch recognizer.state {
        case .began:
            guard let word = wordPoint(at: location, nearestOnly: true) else {
                if let verse = verse(at: location) { onEvent?(.longPress(verse: verse)) }
                return
            }
            isChoosingWords = true
            let selection = WordSelection(word: word)
            wordSelection = selection
            onEvent?(.words(selection, finished: false))
        case .changed:
            guard isChoosingWords, var selection = wordSelection, let word = wordPoint(at: location) else { return }
            guard word != selection.focus else { return }
            selection.focus = word
            wordSelection = selection
            UISelectionFeedbackGenerator().selectionChanged()
            onEvent?(.words(selection, finished: false))
        case .ended, .cancelled, .failed:
            guard isChoosingWords else { return }
            isChoosingWords = false
            // The handles come up once the finger lifts.
            drawWordSelection()
            if let wordSelection { onEvent?(.words(wordSelection, finished: true)) }
        default:
            break
        }
    }

    // MARK: Choosing words

    /// The word at a point: the one under it, or (`nearestOnly` false, while
    /// dragging) the closest one before it, so a finger past the end of a
    /// line or over a verse number still lands on a word.
    func wordPoint(at point: CGPoint, nearestOnly: Bool = false) -> WordPoint? {
        guard textStorage.length > 0, !orderedWords.isEmpty else { return nil }
        let location = CGPoint(x: point.x - textContainerInset.left, y: point.y - textContainerInset.top)
        let glyphIndex = layoutManager.glyphIndex(for: location, in: textContainer)
        if nearestOnly {
            let glyphRect = layoutManager.boundingRect(forGlyphRange: NSRange(location: glyphIndex, length: 1), in: textContainer)
            guard glyphRect.insetBy(dx: -12, dy: -6).contains(location) else { return nil }
        }
        let index = layoutManager.characterIndexForGlyph(at: glyphIndex)
        // The last word starting at or before the character.
        var found = orderedWords[0]
        for item in orderedWords {
            if item.1.range.location <= index { found = item } else { break }
        }
        // On a space between two words: the nearer one.
        if nearestOnly, !NSLocationInRange(index, found.1.range),
           let next = orderedWords.first(where: { $0.1.range.location > index }),
           next.1.range.location - index < index - NSMaxRange(found.1.range) + 1 {
            found = next
        }
        return WordPoint(verse: found.0, word: found.1.index)
    }

    /// This view's characters for the selection: from its first selected
    /// word here to its last (verse numbers and spaces between included).
    private func selectedCharacters() -> (range: NSRange, startsHere: Bool, endsHere: Bool)? {
        guard let selection = wordSelection else { return nil }
        let inside = orderedWords.filter { selection.contains(WordPoint(verse: $0.0, word: $0.1.index)) }
        guard let first = inside.first, let last = inside.last else { return nil }
        let start = first.1.range.location
        let range = NSRange(location: start, length: NSMaxRange(last.1.range) - start)
        return (range,
                WordPoint(verse: first.0, word: first.1.index) == selection.start,
                WordPoint(verse: last.0, word: last.1.index) == selection.end)
    }

    private func drawWordSelection() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard let chosen = selectedCharacters(), chosen.range.length > 0, NSMaxRange(chosen.range) <= textStorage.length else {
            wordLayer.path = nil
            startHandle.isHidden = true
            endHandle.isHidden = true
            handleKnobs = (nil, nil)
            return
        }
        let glyphs = layoutManager.glyphRange(forCharacterRange: chosen.range, actualCharacterRange: nil)
        let path = UIBezierPath()
        var rects: [CGRect] = []
        layoutManager.enumerateEnclosingRects(
            forGlyphRange: glyphs, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: textContainer
        ) { rect, _ in
            let shown = rect.offsetBy(dx: self.textContainerInset.left, dy: self.textContainerInset.top)
            // TextKit can add an empty rect on the next line when the words end a paragraph.
            guard shown.width > 0.5 else { return }
            rects.append(shown)
            path.append(UIBezierPath(roundedRect: shown, cornerRadius: 3))
        }
        let accent = tintColor ?? .systemBlue
        wordLayer.path = path.cgPath
        wordLayer.fillColor = accent.withAlphaComponent(0.28).cgColor

        func place(_ handle: CAShapeLayer, at rect: CGRect?, top: Bool) -> CGPoint? {
            guard let rect else {
                handle.isHidden = true
                return nil
            }
            let x = top ? rect.minX : rect.maxX
            let knob = CGPoint(x: x, y: top ? rect.minY - 4 : rect.maxY + 4)
            let shape = UIBezierPath(rect: CGRect(x: x - 1, y: rect.minY, width: 2, height: rect.height))
            shape.append(UIBezierPath(ovalIn: CGRect(x: knob.x - 5, y: knob.y - 5, width: 10, height: 10)))
            handle.path = shape.cgPath
            handle.fillColor = accent.cgColor
            handle.isHidden = false
            return knob
        }
        // While a long press is still choosing, iPhone shows no handles yet.
        let showsHandles = !isChoosingWords || handlePan?.state == .changed
        // Each handle sits on its own glyph's line (the first and the last
        // chosen glyph), never on whatever line follows the last word.
        func glyphRect(_ glyph: Int) -> CGRect? {
            guard glyph >= 0, glyph < layoutManager.numberOfGlyphs else { return nil }
            let box = layoutManager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: textContainer)
                .offsetBy(dx: textContainerInset.left, dy: textContainerInset.top)
            // As tall as the band on that line, so the handle matches the tint.
            let band = rects.first { $0.intersects(box.insetBy(dx: 0, dy: box.height / 4)) }
            return band.map { CGRect(x: box.minX, y: $0.minY, width: box.width, height: $0.height) } ?? box
        }
        let firstRect = glyphRect(glyphs.location) ?? rects.first
        let lastRect = glyphRect(NSMaxRange(glyphs) - 1) ?? rects.last
        handleKnobs.start = place(startHandle, at: chosen.startsHere && showsHandles ? firstRect : nil, top: true)
        handleKnobs.end = place(endHandle, at: chosen.endsHere && showsHandles ? lastRect : nil, top: false)
    }

    /// Which handle a drag starts on, if any.
    private var draggedHandleIsStart: Bool?
    /// The end that stays put while a handle is dragged (fixed when the
    /// drag starts, so dragging past it turns the selection round).
    private var fixedEnd: WordPoint?

    @objc private func handleHandlePan(_ recognizer: UIPanGestureRecognizer) {
        let location = recognizer.location(in: self)
        switch recognizer.state {
        case .began:
            isChoosingWords = true
            if let selection = wordSelection, let dragsStart = draggedHandleIsStart {
                fixedEnd = dragsStart ? selection.end : selection.start
            }
        case .changed:
            guard var selection = wordSelection, let fixed = fixedEnd, let word = wordPoint(at: location) else { return }
            // The other end stays put; the dragged end follows the finger.
            guard selection.anchor != fixed || selection.focus != word else { return }
            selection = WordSelection(anchor: fixed, focus: word)
            wordSelection = selection
            UISelectionFeedbackGenerator().selectionChanged()
            onEvent?(.words(selection, finished: false))
        default:
            isChoosingWords = false
            draggedHandleIsStart = nil
            fixedEnd = nil
            drawWordSelection()
            if let wordSelection { onEvent?(.words(wordSelection, finished: true)) }
        }
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === handlePan else { return super.gestureRecognizerShouldBegin(gestureRecognizer) }
        let location = gestureRecognizer.location(in: self)
        let reach: CGFloat = 28
        func near(_ knob: CGPoint?) -> Bool {
            guard let knob else { return false }
            return hypot(location.x - knob.x, location.y - knob.y) <= reach
        }
        if near(handleKnobs.start) {
            draggedHandleIsStart = true
            return true
        }
        if near(handleKnobs.end) {
            draggedHandleIsStart = false
            return true
        }
        return false
    }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        drawWordSelection()
    }

    private var laidOutSize: CGSize = .zero

    override func layoutSubviews() {
        super.layoutSubviews()
        // Only a new size moves the words (scrolling calls this every frame).
        guard bounds.size != laidOutSize else { return }
        laidOutSize = bounds.size
        if wordSelection != nil { drawWordSelection() }
    }
}
