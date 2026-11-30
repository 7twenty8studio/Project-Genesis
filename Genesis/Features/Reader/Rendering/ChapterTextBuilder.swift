import UIKit

extension NSAttributedString.Key {
    /// `Int` raw value of the `VerseID` a run of text belongs to.
    static let verseID = NSAttributedString.Key("genesis.verseID")
    /// On a footnote marker: the note's text (`String`).
    static let footnoteText = NSAttributedString.Key("genesis.footnoteText")
    /// On a licensed Bible's copyright notice: the publisher's site (`URL`).
    static let publisherLink = NSAttributedString.Key("genesis.publisherLink")
    /// On a chapter's large first letter (and its illuminated picture): the
    /// `LargeInitialMark` that HighlightLayoutManager draws. The characters
    /// themselves are laid out at the body size, so the line keeps its height.
    static let largeInitial = NSAttributedString.Key("genesis.largeInitial")
}

/// Per-person marks drawn over a chapter. Scripture text itself is never changed.
struct ChapterDecorations: Equatable {
    var highlights: [VerseID: HighlightColor] = [:]
    /// Highlights on some words of a verse, in this Bible (`WordHighlight`),
    /// drawn over the verse's own highlight.
    var wordMarks: [VerseID: [WordMark]] = [:]
    var selection: Set<VerseID> = []
    var notedVerses: Set<VerseID> = []
    /// The verse being read aloud.
    var playing: VerseID?
}

/// A chapter laid out as styled text, plus where each verse starts.
struct BuiltChapter {
    let chapter: Chapter
    let text: NSAttributedString
    /// Character offset of each verse's first character (its number, if shown).
    let verseOffsets: [VerseID: Int]
    /// Where each verse's words are in `text` (`WordPositions`), for selecting
    /// and highlighting part of a verse.
    var verseWords: [VerseID: [NSRange]] = [:]

    /// The words a page (a range of `text`) shows, moved to the page's own
    /// offsets, each with its place in its verse.
    func words(onPage page: NSRange) -> [VerseID: [WordSlot]] {
        var result: [VerseID: [WordSlot]] = [:]
        for (verse, ranges) in verseWords {
            var slots: [WordSlot] = []
            for (index, range) in ranges.enumerated() {
                let shown = NSIntersectionRange(range, page)
                guard shown.length > 0 else { continue }
                slots.append(WordSlot(index: index, range: NSRange(location: shown.location - page.location, length: shown.length)))
            }
            if !slots.isEmpty { result[verse] = slots }
        }
        return result
    }

    /// The verse at or after a character offset.
    func verse(atOffset offset: Int) -> VerseID? {
        guard text.length > 0 else { return nil }
        var index = min(max(offset, 0), text.length - 1)
        while index < text.length {
            var range = NSRange()
            if let raw = text.attribute(.verseID, at: index, effectiveRange: &range) as? Int {
                return VerseID(rawValue: raw)
            }
            index = NSMaxRange(range)
        }
        return chapter.verses.last?.id
    }
}

/// One word of a verse as shown in a text view: its place in the verse
/// (counting from 0) and its characters in that view's text.
struct WordSlot: Equatable {
    let index: Int
    let range: NSRange
}

/// Builds the attributed text for a chapter: title, headings, verse numbers,
/// paragraphs and poetry, with highlights and selection applied.
@MainActor
enum ChapterTextBuilder {
    static func build(_ chapter: Chapter, style: ReaderStyle, decorations: ChapterDecorations) -> BuiltChapter {
        let palette = style.palette
        let size = style.fontSize
        let bodyFont = style.font.uiFont(size: size)
        let result = NSMutableAttributedString()
        var offsets: [VerseID: Int] = [:]
        var verseWords: [VerseID: [NSRange]] = [:]

        appendTitle(for: chapter, style: style, into: result)

        // Every line of Scripture is exactly as tall as a line of body text,
        // so a large first letter, a highlight, a verse number or a footnote
        // marker never pushes its line apart from the others.
        let lineHeight = (bodyFont.lineHeight * style.lineHeightMultiple).rounded()
        let prose = paragraphStyle(style: style, firstLineIndent: 0, headIndent: 0, lineHeight: lineHeight)
        let poetry = paragraphStyle(style: style, firstLineIndent: size * 1.2, headIndent: size * 2.4, lineHeight: lineHeight)
        var currentParagraph = prose
        let headingsByVerse = Dictionary(grouping: chapter.headings, by: \.beforeVerse)
        let noteMarker = noteMarkerAttachment(font: bodyFont, color: palette.uiAccent)
        let footnotesByVerse = Dictionary(grouping: chapter.footnotes, by: \.verse)
        var footnoteNumber = 0

        for (index, verse) in chapter.verses.enumerated() {
            let previous = index > 0 ? chapter.verses[index - 1] : nil
            let opensWithInitial = index == 0 && verse.id.verse == 1 && style.largeInitial

            for heading in headingsByVerse[verse.id.verse] ?? [] {
                if result.length > 0 { result.append(NSAttributedString(string: "\n")) }
                result.append(NSAttributedString(string: heading.text, attributes: [
                    .font: style.font.uiFont(size: size * 0.82, italic: true),
                    .foregroundColor: palette.uiSecondaryText,
                    .paragraphStyle: paragraphStyle(style: style, firstLineIndent: 0, headIndent: 0, spacingBefore: size * 0.4),
                ]))
            }

            // Decide whether this verse starts a new line.
            let startsNewParagraph = index == 0
                || style.layout == .versePerLine
                || verse.isPoetry
                || verse.startsParagraph
                || (previous?.isPoetry ?? false)
            if startsNewParagraph {
                currentParagraph = verse.isPoetry ? poetry : prose
                if opensWithInitial {
                    currentParagraph = openingParagraph(
                        currentParagraph, verse: verse, style: style, bodyFont: bodyFont, lineHeight: lineHeight
                    )
                }
            }
            let paragraph = currentParagraph
            if result.length > 0 {
                result.append(NSAttributedString(string: startsNewParagraph ? "\n" : " ", attributes: [.font: bodyFont, .paragraphStyle: paragraph]))
            }

            offsets[verse.id] = result.length
            var attributes: [NSAttributedString.Key: Any] = [
                .font: bodyFont,
                .foregroundColor: palette.uiText,
                .paragraphStyle: paragraph,
                .verseID: verse.id.rawValue,
            ]
            if let color = decorations.highlights[verse.id] {
                attributes[.backgroundColor] = color.textBackground(onDarkTheme: style.theme.isDark)
            }
            if decorations.playing == verse.id {
                attributes[.backgroundColor] = palette.uiAccent.withAlphaComponent(style.theme.isDark ? 0.28 : 0.16)
            }

            // The chapter opens with a large first letter instead of "1",
            // as printed Bibles do (the chapter number is above it).
            if style.showsVerseNumbers && !opensWithInitial {
                var numberAttributes = attributes
                numberAttributes[.font] = style.font.uiFont(size: size * 0.58, weight: .semibold)
                numberAttributes[.foregroundColor] = palette.uiAccent
                numberAttributes[.baselineOffset] = size * 0.32
                numberAttributes[.backgroundColor] = nil
                result.append(NSAttributedString(string: "\(verse.numberLabel)\u{2009}", attributes: numberAttributes))
            }

            var textAttributes = attributes
            if style.differentiatesWithoutColor, let color = decorations.highlights[verse.id] {
                textAttributes[.underlineStyle] = color.underline.rawValue
                textAttributes[.underlineColor] = palette.uiText.withAlphaComponent(0.55)
            }
            if decorations.selection.contains(verse.id) {
                textAttributes[.underlineStyle] = NSUnderlineStyle.thick.rawValue | NSUnderlineStyle.patternDot.rawValue
                textAttributes[.underlineColor] = palette.uiAccent
            }
            // Poetry lines stay in one paragraph so indentation is consistent.
            let text = verse.text.replacingOccurrences(of: "\n", with: "\u{2028}")
            // Where the verse's own characters start (after an illuminated
            // letter's picture), for placing footnote markers.
            var textStart = result.length
            if opensWithInitial, let split = initialSplit(text), style.initialStyle == .illuminated,
               let ornament = illuminatedInitial(split.initial, style: style, bodyFont: bodyFont) {
                // The illuminated letter is a picture placed just before the
                // verse. The verse's own characters follow it unchanged: the
                // drawn letter is hidden (clear and almost no width) so it
                // isn't shown twice, but it's still there for VoiceOver,
                // search and the verse offsets. The picture is U+FFFC, an
                // extra character before the verse, never inside it.
                // The picture in the text is an empty placeholder as wide as
                // the ornament but no taller than the body text, so the line
                // keeps its height; HighlightLayoutManager draws the ornament
                // over it, rising above the line.
                let ornamentImage = ornament.image
                let mark = ornamentImage.map { LargeInitialMark(image: $0, descender: bodyFont.descender) }
                let placeholder = NSTextAttachment(image: Self.clearPixel)
                placeholder.bounds = CGRect(x: 0, y: 0, width: ornament.bounds.width > 0 ? ornament.bounds.width : (ornamentImage?.size.width ?? 0), height: 1)
                let picture = NSMutableAttributedString(attributedString: NSAttributedString(attachment: placeholder))
                var pictureAttributes = attributes
                pictureAttributes[.font] = bodyFont
                pictureAttributes[.largeInitial] = mark
                picture.addAttributes(pictureAttributes, range: NSRange(location: 0, length: picture.length))
                result.append(picture)
                textStart = result.length

                var hiddenAttributes = textAttributes
                hiddenAttributes[.font] = UIFont(descriptor: bodyFont.fontDescriptor, size: 0.1)
                hiddenAttributes[.foregroundColor] = UIColor.clear
                // The highlight stays on (it draws nothing for this letter), so
                // the picture and the words are one highlighted run.
                hiddenAttributes[.underlineStyle] = nil
                hiddenAttributes[.largeInitial] = mark
                result.append(NSAttributedString(string: split.initial, attributes: hiddenAttributes))
                result.append(NSAttributedString(string: split.rest, attributes: textAttributes))
            } else if opensWithInitial, let split = initialSplit(text) {
                // Only the styling changes: the letters are the verse's own.
                // They're laid out at the body size (hidden, with room after
                // them for the large letter) so the first line is exactly as
                // tall as the others; HighlightLayoutManager draws the large
                // letter in their place, standing on the baseline.
                let largeFont = style.font.uiFont(size: size * 2.6)
                let initial = NSMutableAttributedString(string: split.initial, attributes: textAttributes)
                let bodyWidth = initial.size().width
                let largeWidth = NSAttributedString(string: split.initial, attributes: [.font: largeFont]).size().width
                let mark = LargeInitialMark(text: split.initial, font: largeFont, color: palette.uiAccent)
                let whole = NSRange(location: 0, length: initial.length)
                initial.addAttributes([.foregroundColor: UIColor.clear, .largeInitial: mark], range: whole)
                initial.addAttribute(.kern, value: max(0, largeWidth - bodyWidth), range: NSRange(location: initial.length - 1, length: 1))
                result.append(initial)
                result.append(NSAttributedString(string: split.rest, attributes: textAttributes))
            } else {
                result.append(NSAttributedString(string: text, attributes: textAttributes))
            }

            // Where the verse's words are, before footnote markers go in
            // (then moved past them, `shifted`).
            let wordsInVerse = WordPositions.ranges(in: text)
            var insertedMarkers: [(offset: Int, length: Int)] = []

            // Footnote markers, small letters in the accent colour, inserted
            // between the verse's characters but never part of its text
            // (copying, sharing and search use the verse itself).
            if let notes = footnotesByVerse[verse.id], !notes.isEmpty {
                let length = (text as NSString).length
                let numbered = notes.map { note -> (Footnote, Int) in
                    defer { footnoteNumber += 1 }
                    return (note, footnoteNumber)
                }
                for (note, number) in numbered.reversed() {
                    var markerAttributes = attributes
                    markerAttributes[.font] = UIFont.systemFont(ofSize: size * 0.55, weight: .semibold)
                    markerAttributes[.foregroundColor] = palette.uiAccent
                    markerAttributes[.baselineOffset] = size * 0.38
                    markerAttributes[.backgroundColor] = nil
                    markerAttributes[.footnoteText] = note.text
                    let marker = NSAttributedString(string: Self.footnoteLabel(number), attributes: markerAttributes)
                    let offset = min(max(0, note.offset), length)
                    result.insert(marker, at: textStart + offset)
                    insertedMarkers.append((offset, marker.length))
                }
            }

            let placedWords = wordsInVerse.map { Self.shifted($0, by: insertedMarkers, from: textStart) }
            verseWords[verse.id] = placedWords
            if decorations.playing != verse.id, let marks = decorations.wordMarks[verse.id] {
                applyWordMarks(
                    marks, words: placedWords, style: style, into: result
                )
            }

            if decorations.notedVerses.contains(verse.id), let noteMarker {
                let marker = NSMutableAttributedString(string: "\u{2009}")
                marker.append(NSAttributedString(attachment: noteMarker))
                marker.addAttributes([.verseID: verse.id.rawValue, .paragraphStyle: paragraph], range: NSRange(location: 0, length: marker.length))
                result.append(marker)
            }
        }

        // A licensed Bible's copyright notice, as its licence requires: small
        // and apart from the text, never part of a verse.
        if let notice = chapter.copyrightNotice, !notice.isEmpty {
            result.append(NSAttributedString(string: "\n"))
            var noticeAttributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: max(11, size * 0.6)),
                .foregroundColor: palette.uiSecondaryText,
                .paragraphStyle: paragraphStyle(style: style, firstLineIndent: 0, headIndent: 0, spacingBefore: size * 1.2),
            ]
            // The publisher's licence asks for a one-step link to its site
            // wherever its text is shown: the whole notice opens it.
            if let url = chapter.publisherURL {
                noticeAttributes[.publisherLink] = url
                noticeAttributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
                noticeAttributes[.underlineColor] = palette.uiSecondaryText.withAlphaComponent(0.5)
            }
            result.append(NSAttributedString(string: notice, attributes: noticeAttributes))
        }

        var built = BuiltChapter(chapter: chapter, text: result, verseOffsets: offsets)
        built.verseWords = verseWords
        return built
    }

    /// A word's characters (`range`, in the verse's own text) once the
    /// verse starts at `start` and footnote markers went in at `markers`
    /// (offsets in the verse's text): a marker at or before the word's start
    /// moves all of it, one inside it makes it longer.
    nonisolated static func shifted(_ range: NSRange, by markers: [(offset: Int, length: Int)], from start: Int) -> NSRange {
        let end = NSMaxRange(range)
        let before = markers.filter { $0.offset <= range.location }.reduce(0) { $0 + $1.length }
        let within = markers.filter { $0.offset > range.location && $0.offset < end }.reduce(0) { $0 + $1.length }
        return NSRange(location: start + range.location + before, length: range.length + within)
    }

    /// Paints word highlights over a verse: from the first word's start to
    /// the last word's end, spaces between included, in the mark's colour
    /// (over the verse's own).
    private static func applyWordMarks(
        _ marks: [WordMark], words: [NSRange], style: ReaderStyle, into result: NSMutableAttributedString
    ) {
        let dark = style.theme.isDark
        for mark in marks where mark.range.first >= 0 && mark.range.last < words.count && mark.range.first <= mark.range.last {
            let start = words[mark.range.first].location
            let span = NSRange(location: start, length: NSMaxRange(words[mark.range.last]) - start)
            guard span.length > 0, NSMaxRange(span) <= result.length else { continue }
            result.addAttribute(.backgroundColor, value: mark.color.textBackground(onDarkTheme: dark), range: span)
            if style.differentiatesWithoutColor {
                result.addAttribute(.underlineStyle, value: mark.color.underline.rawValue, range: span)
                result.addAttribute(.underlineColor, value: style.palette.uiText.withAlphaComponent(0.55), range: span)
            }
            // Footnote markers stay unmarked, as in a highlighted verse.
            var markers: [NSRange] = []
            result.enumerateAttribute(.footnoteText, in: span) { value, range, _ in
                if value != nil { markers.append(range) }
            }
            for range in markers { result.removeAttribute(.backgroundColor, range: range) }
        }
    }

    /// Plain text for copying or sharing, with the reference and translation.
    static func shareText(for verses: [Verse], translation: Translation) -> String {
        guard let reference = PassageReference(verses: verses.map(\.id)) else { return "" }
        let body = verses.map { verses.count > 1 ? "\($0.numberLabel) \($0.plainText)" : $0.plainText }.joined(separator: " ")
        return "\u{201C}\(body)\u{201D}\n\u{2014} \(reference.description(in: translation.language)) (\(translation.abbreviation))"
    }

    /// Plain text for copying or sharing some words: exactly as the verses
    /// have them, with the reference and translation.
    static func shareText(words: WordSelection, in verses: [Verse], translation: Translation) -> String {
        guard let reference = PassageReference(verses: verses.map(\.id)) else { return "" }
        let body = words.text(in: verses)
        return "\u{201C}\(body)\u{201D}\n\u{2014} \(reference.description(in: translation.language)) (\(translation.abbreviation))"
    }

    // MARK: - Pieces

    /// A footnote's marker: a, b, … z, then aa, bb, … as printed Bibles do.
    nonisolated static func footnoteLabel(_ number: Int) -> String {
        let letters = Array("abcdefghijklmnopqrstuvwxyz")
        return String(repeating: letters[number % letters.count], count: number / letters.count + 1)
    }

    /// The text up to and including its first letter (so an opening quotation
    /// mark stays with it), and the rest; nil if there's no letter. The two
    /// parts together are exactly the original text.
    nonisolated static func initialSplit(_ text: String) -> (initial: String, rest: String)? {
        guard let letter = text.firstIndex(where: \.isLetter) else { return nil }
        let end = text.index(after: letter)
        return (String(text[..<end]), String(text[end...]))
    }

    /// An illuminated initial: the opening letter (with any quotation mark
    /// before it) drawn inside a square frame with a fine double border,
    /// small corner flourishes and a soft fill in the theme's tones, about two
    /// lines tall. TextKit 1 can't wrap lines around an inline picture (and
    /// pages would need matching exclusion paths), so it sits in the first
    /// line, its foot on the text's descender, and rises above it into room
    /// kept before the paragraph (`openingParagraph`), so every line of the
    /// chapter keeps the same height.
    static func illuminatedInitial(_ initial: String, style: ReaderStyle, bodyFont: UIFont) -> NSTextAttachment? {
        guard let letter = initial.last else { return nil }
        let palette = style.palette
        let accent = palette.uiAccent
        let side = illuminatedSide(bodyFont: bodyFont)
        guard side > 8 else { return nil }
        let gap = (style.fontSize * 0.22).rounded()
        let canvas = CGSize(width: side + gap, height: side)

        // The letter, with any opening punctuation smaller before it, sized to
        // sit comfortably inside the inner frame.
        var letterSize = side * 0.6
        func makeLettering(_ size: CGFloat) -> NSAttributedString {
            let font = style.font.uiFont(size: size, weight: .semibold)
            let text = NSMutableAttributedString()
            let prefix = String(initial.dropLast())
            if !prefix.isEmpty {
                text.append(NSAttributedString(string: prefix, attributes: [
                    .font: style.font.uiFont(size: size * 0.5),
                    .foregroundColor: accent,
                ]))
            }
            text.append(NSAttributedString(string: String(letter), attributes: [.font: font, .foregroundColor: accent]))
            return text
        }
        var drawn = makeLettering(letterSize)
        let maxWidth = side * 0.7
        if drawn.size().width > maxWidth {
            letterSize *= maxWidth / drawn.size().width
            drawn = makeLettering(letterSize)
        }
        let letterFont = style.font.uiFont(size: letterSize, weight: .semibold)
        let lettering = drawn

        let format = UIGraphicsImageRendererFormat.preferred()
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: canvas, format: format).image { context in
            let cg = context.cgContext
            let unit = side * 0.09
            let outer = CGRect(x: 0, y: 0, width: side, height: side).insetBy(dx: unit * 0.45, dy: unit * 0.45)
            let inner = outer.insetBy(dx: unit * 0.55, dy: unit * 0.55)

            // Soft fill: the page's surface, warmed with the accent towards the lower corner.
            palette.uiSurface.setFill()
            UIRectFill(outer)
            cg.saveGState()
            UIBezierPath(rect: outer).addClip()
            let tint = style.theme.isDark ? 0.22 : 0.16
            let colors = [accent.withAlphaComponent(tint * 0.35).cgColor, accent.withAlphaComponent(tint).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: nil, colors: colors, locations: [0, 1]) {
                cg.drawLinearGradient(gradient, start: CGPoint(x: outer.minX, y: outer.minY), end: CGPoint(x: outer.maxX, y: outer.maxY), options: [])
            }
            cg.restoreGState()

            // A fine double border.
            accent.setStroke()
            let outerBorder = UIBezierPath(rect: outer)
            outerBorder.lineWidth = max(1, side * 0.025)
            outerBorder.stroke()
            accent.withAlphaComponent(0.75).setStroke()
            let innerBorder = UIBezierPath(rect: inner)
            innerBorder.lineWidth = max(0.5, side * 0.012)
            innerBorder.stroke()

            // Corner flourishes: a diamond on each outer corner and a small
            // curl with a dot inside each inner corner.
            let corners: [(CGPoint, CGPoint, CGFloat, CGFloat)] = [
                (CGPoint(x: outer.minX, y: outer.minY), CGPoint(x: inner.minX, y: inner.minY), 1, 1),
                (CGPoint(x: outer.maxX, y: outer.minY), CGPoint(x: inner.maxX, y: inner.minY), -1, 1),
                (CGPoint(x: outer.minX, y: outer.maxY), CGPoint(x: inner.minX, y: inner.maxY), 1, -1),
                (CGPoint(x: outer.maxX, y: outer.maxY), CGPoint(x: inner.maxX, y: inner.maxY), -1, -1),
            ]
            accent.setFill()
            for (outerCorner, innerCorner, dx, dy) in corners {
                let r = unit * 0.42
                let diamond = UIBezierPath()
                diamond.move(to: CGPoint(x: outerCorner.x, y: outerCorner.y - r))
                diamond.addLine(to: CGPoint(x: outerCorner.x + r, y: outerCorner.y))
                diamond.addLine(to: CGPoint(x: outerCorner.x, y: outerCorner.y + r))
                diamond.addLine(to: CGPoint(x: outerCorner.x - r, y: outerCorner.y))
                diamond.close()
                diamond.fill()

                let curl = UIBezierPath()
                curl.move(to: CGPoint(x: innerCorner.x + dx * unit * 1.9, y: innerCorner.y + dy * unit * 0.4))
                curl.addQuadCurve(
                    to: CGPoint(x: innerCorner.x + dx * unit * 0.4, y: innerCorner.y + dy * unit * 1.9),
                    controlPoint: CGPoint(x: innerCorner.x + dx * unit * 0.45, y: innerCorner.y + dy * unit * 0.45)
                )
                curl.lineWidth = max(0.5, side * 0.014)
                curl.lineCapStyle = .round
                curl.stroke()
                let dotRadius = unit * 0.2
                let dotCenter = CGPoint(x: innerCorner.x + dx * unit * 1.05, y: innerCorner.y + dy * unit * 1.05)
                UIBezierPath(ovalIn: CGRect(x: dotCenter.x - dotRadius, y: dotCenter.y - dotRadius, width: dotRadius * 2, height: dotRadius * 2)).fill()
            }

            // The letter, its capital height centred in the frame.
            let width = lettering.size().width
            let baseline = outer.midY + letterFont.capHeight / 2
            lettering.draw(at: CGPoint(x: outer.midX - width / 2, y: baseline - letterFont.ascender))
        }

        let attachment = NSTextAttachment(image: image)
        attachment.bounds = CGRect(x: 0, y: bodyFont.descender, width: canvas.width, height: canvas.height)
        return attachment
    }

    /// A transparent 1×1 picture for the illuminated letter's placeholder (an
    /// attachment without a picture would show a document icon).
    private static let clearPixel: UIImage = {
        let format = UIGraphicsImageRendererFormat.preferred()
        format.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1), format: format).image { _ in }
    }()

    /// The illuminated initial's height: a fixed share of the line height,
    /// since fonts' descenders vary too much (New York's is deep) for "two
    /// lines minus the descender" to hold.
    static func illuminatedSide(bodyFont: UIFont) -> CGFloat {
        (bodyFont.lineHeight * 1.8).rounded(.up)
    }

    private static func appendTitle(for chapter: Chapter, style: ReaderStyle, into result: NSMutableAttributedString) {
        let palette = style.palette
        let size = style.fontSize
        let centered = NSMutableParagraphStyle()
        centered.alignment = .center

        let bookTitle = NSMutableParagraphStyle()
        bookTitle.alignment = .center
        bookTitle.paragraphSpacing = size * 0.2

        result.append(NSAttributedString(string: chapter.book.name(in: style.bibleLanguage).uppercased() + "\n", attributes: [
            .font: style.font.uiFont(size: size * 0.7, weight: .medium),
            .foregroundColor: palette.uiSecondaryText,
            .kern: size * 0.12,
            .paragraphStyle: bookTitle,
        ]))

        let numberStyle = NSMutableParagraphStyle()
        numberStyle.alignment = .center
        numberStyle.paragraphSpacing = size * 1.1
        result.append(NSAttributedString(string: "\(chapter.id.chapter)", attributes: [
            .font: style.font.uiFont(size: size * 2.4, weight: .light),
            .foregroundColor: palette.uiAccent,
            .paragraphStyle: numberStyle,
        ]))
    }

    /// The chapter's first paragraph: the same lines, with room kept above
    /// it for the large first letter, which stands on the first line's
    /// baseline and rises above it (a raised initial, as many printed Bibles
    /// set it). The room goes before the paragraph, never between its lines.
    static func openingParagraph(
        _ base: NSParagraphStyle,
        verse: Verse,
        style: ReaderStyle,
        bodyFont: UIFont,
        lineHeight: CGFloat
    ) -> NSParagraphStyle {
        let text = verse.text.replacingOccurrences(of: "\n", with: "\u{2028}")
        guard let split = initialSplit(text) else { return base }
        let rise: CGFloat
        if style.initialStyle == .illuminated, illuminatedSide(bodyFont: bodyFont) > 8 {
            // The picture's foot is on the descender (see illuminatedInitial).
            rise = illuminatedSide(bodyFont: bodyFont) + bodyFont.descender
        } else {
            let font = style.font.uiFont(size: style.fontSize * 2.6)
            rise = LargeInitialMetrics.rise(of: split.initial, capHeight: font.capHeight, ascender: font.ascender)
        }
        let extra = LargeInitialMetrics.roomAbove(
            rise: rise, lineHeight: lineHeight, bodyDescender: bodyFont.descender, fontSize: style.fontSize
        )
        guard extra > 0, let opening = base.mutableCopy() as? NSMutableParagraphStyle else { return base }
        opening.paragraphSpacingBefore += extra
        return opening
    }

    private static func paragraphStyle(
        style: ReaderStyle,
        firstLineIndent: CGFloat,
        headIndent: CGFloat,
        spacingBefore: CGFloat = 0,
        lineHeight: CGFloat? = nil
    ) -> NSParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        if let lineHeight {
            paragraph.minimumLineHeight = lineHeight
            paragraph.maximumLineHeight = lineHeight
        } else {
            paragraph.lineHeightMultiple = style.lineHeightMultiple
        }
        paragraph.paragraphSpacing = style.paragraphSpacing
        paragraph.paragraphSpacingBefore = spacingBefore
        paragraph.firstLineHeadIndent = firstLineIndent
        paragraph.headIndent = headIndent
        paragraph.hyphenationFactor = 0.15
        paragraph.lineBreakStrategy = .standard
        // The Bible's own direction, not the first letter's: the KJV opens
        // Psalm 119's stanzas with a Hebrew letter, which would otherwise
        // set the whole paragraph right to left (ScriptureDirection).
        paragraph.baseWritingDirection = Locale.Language(identifier: style.bibleLanguage).characterDirection == .rightToLeft
            ? .rightToLeft : .leftToRight
        return paragraph
    }

    private static func noteMarkerAttachment(font: UIFont, color: UIColor) -> NSTextAttachment? {
        let configuration = UIImage.SymbolConfiguration(pointSize: font.pointSize * 0.62, weight: .regular)
        guard let image = UIImage(systemName: "note.text", withConfiguration: configuration)?
            .withTintColor(color, renderingMode: .alwaysOriginal) else { return nil }
        let attachment = NSTextAttachment(image: image)
        attachment.bounds = CGRect(x: 0, y: font.capHeight * 0.1, width: image.size.width, height: image.size.height)
        return attachment
    }
}
