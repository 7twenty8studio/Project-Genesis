import Foundation
import SwiftData

// Highlights on part of a verse (VRS-20): a few words in their own colour,
// drawn over the verse's own highlight if it has one.
//
// A word highlight is stored as word positions (the verse, the Bible it was
// made in, the first and last word), never the words themselves. It belongs
// to that Bible: another translation's words are different, so it shows
// only there. Whole-verse highlights still follow the reader across Bibles.
//
// Words are counted the same way on iPhone and Android (`WordPositions`; Android `VerseWords`,
// supabase/functions/_shared/fixtures/word_highlights.json).

/// A run of words in one verse, by position: `first` and `last` count from
/// 0 and include both ends.
struct WordRange: Hashable, Codable, Sendable {
    var first: Int
    var last: Int

    init(first: Int, last: Int) {
        self.first = min(first, last)
        self.last = max(first, last)
    }

    /// From an anchor word to another, in either direction.
    init(from anchor: Int, to other: Int) {
        self.init(first: anchor, last: other)
    }

    func contains(_ word: Int) -> Bool { word >= first && word <= last }

    func overlaps(_ other: WordRange) -> Bool { first <= other.last && other.first <= last }

    var count: Int { last - first + 1 }
}

/// Where a verse's words are: runs of characters between white space.
/// Punctuation stays with its word ("beginning," is one word), as when
/// selecting text on iPhone. Counted on the verse's own text, exactly as the
/// Bible's file holds it.
enum WordPositions {
    /// Each word's characters, as UTF-16 ranges (NSString offsets) in `text`.
    static func ranges(in text: String) -> [NSRange] {
        var result: [NSRange] = []
        var start: Int?
        var offset = 0
        for scalar in text.unicodeScalars {
            let width = scalar.utf16.count
            if isSpace(scalar) {
                if let begun = start {
                    result.append(NSRange(location: begun, length: offset - begun))
                    start = nil
                }
            } else if start == nil {
                start = offset
            }
            offset += width
        }
        if let begun = start { result.append(NSRange(location: begun, length: offset - begun)) }
        return result
    }

    /// The words themselves, for tests and the shared fixture.
    static func words(in text: String) -> [String] {
        let string = text as NSString
        return ranges(in: text).map { string.substring(with: $0) }
    }

    /// The exact words of a range, as they stand in the verse (for copying
    /// and sharing a part of a verse). Nil if the verse has fewer words.
    static func text(of range: WordRange, in text: String) -> String? {
        let words = ranges(in: text)
        guard range.first >= 0, range.last < words.count else { return nil }
        let start = words[range.first].location
        let end = NSMaxRange(words[range.last])
        let piece = (text as NSString).substring(with: NSRange(location: start, length: end - start))
        // A poetry line break inside the piece reads as a space, as `plainText` does.
        return piece.replacingOccurrences(of: "\n", with: " ")
    }

    /// Unicode White_Space, the same set Android uses (`VerseWords` in WordHighlights.kt).
    static func isSpace(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x09...0x0D, 0x20, 0x85, 0xA0, 0x1680, 0x2000...0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000:
            true
        default:
            false
        }
    }
}

/// One word of a chapter: its verse and its place in the verse.
struct WordPoint: Hashable, Comparable, Sendable {
    var verse: VerseID
    var word: Int

    static func < (lhs: WordPoint, rhs: WordPoint) -> Bool {
        (lhs.verse, lhs.word) < (rhs.verse, rhs.word)
    }
}

/// Words being selected in the reader (a long press, then the handles):
/// from the word first pressed (`anchor`) to the one under the finger
/// (`focus`), in either direction and across verses of one chapter.
struct WordSelection: Hashable, Sendable {
    var anchor: WordPoint
    var focus: WordPoint

    init(anchor: WordPoint, focus: WordPoint) {
        self.anchor = anchor
        self.focus = focus
    }

    init(word: WordPoint) {
        self.init(anchor: word, focus: word)
    }

    var start: WordPoint { min(anchor, focus) }
    var end: WordPoint { max(anchor, focus) }

    func contains(_ point: WordPoint) -> Bool { point >= start && point <= end }

    /// The selection as one word range per verse, for saving (one record
    /// per verse, `StudyStore.paintWords`): `verses` are the chapter's
    /// verses in order with how many words each has. A verse inside the
    /// selection is taken whole; one with no words is left out.
    func perVerse(_ verses: [(verse: VerseID, words: Int)]) -> [(verse: VerseID, range: WordRange)] {
        verses.compactMap { item in
            guard item.verse >= start.verse, item.verse <= end.verse, item.words > 0 else { return nil }
            let first = item.verse == start.verse ? start.word : 0
            let last = item.verse == end.verse ? end.word : item.words - 1
            let clampedFirst = min(max(first, 0), item.words - 1)
            let clampedLast = min(max(last, 0), item.words - 1)
            guard clampedFirst <= clampedLast else { return nil }
            return (verse: item.verse, range: WordRange(first: clampedFirst, last: clampedLast))
        }
    }

    /// The selected words exactly as the verses have them, one verse after
    /// another (copying and sharing part of a passage).
    func text(in verses: [Verse]) -> String {
        let counted = verses.map { (verse: $0.id, words: WordPositions.ranges(in: $0.text).count) }
        let byID = Dictionary(verses.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return perVerse(counted).compactMap { item in
            byID[item.verse].flatMap { WordPositions.text(of: item.range, in: $0.text) }
        }.joined(separator: " ")
    }
}

/// A word highlight's place and colour, without the record around it.
struct WordMark: Hashable, Sendable {
    var range: WordRange
    var color: HighlightColor
}

/// Painting a colour (or the eraser) over some words of a verse that may
/// already have word highlights: what's under the new range is replaced,
/// marks on either side are trimmed or split, and neighbours of the same
/// colour join up. Pure, so iPhone and Android agree (the shared fixture).
enum WordMarks {
    static func applying(_ color: HighlightColor?, to range: WordRange, over existing: [WordMark]) -> [WordMark] {
        var result: [WordMark] = []
        for mark in existing {
            guard mark.range.overlaps(range) else {
                result.append(mark)
                continue
            }
            if mark.range.first < range.first {
                result.append(WordMark(range: WordRange(first: mark.range.first, last: range.first - 1), color: mark.color))
            }
            if mark.range.last > range.last {
                result.append(WordMark(range: WordRange(first: range.last + 1, last: mark.range.last), color: mark.color))
            }
        }
        if let color { result.append(WordMark(range: range, color: color)) }
        return joined(result)
    }

    /// Sorted, with touching marks of one colour made one.
    static func joined(_ marks: [WordMark]) -> [WordMark] {
        let sorted = marks.sorted { $0.range.first < $1.range.first }
        var result: [WordMark] = []
        for mark in sorted {
            if let last = result.last, last.color == mark.color, last.range.last + 1 >= mark.range.first {
                result[result.count - 1].range = WordRange(first: last.range.first, last: max(last.range.last, mark.range.last))
            } else {
                result.append(mark)
            }
        }
        return result
    }
}

/// Some words of a verse in one Bible, highlighted in their own colour.
@Model
final class WordHighlight {
    @Attribute(.unique) var id: UUID
    var verseRaw: Int
    /// The Bible the words were highlighted in (`Translation.id`).
    var translationID: String
    var firstWord: Int
    var lastWord: Int
    var colorRaw: String
    var createdAt: Date
    var updatedAt: Date

    init(verse: VerseID, translationID: String, range: WordRange, color: HighlightColor, date: Date = .now) {
        id = UUID()
        verseRaw = verse.rawValue
        self.translationID = translationID
        firstWord = range.first
        lastWord = range.last
        colorRaw = color.rawValue
        createdAt = date
        updatedAt = date
    }

    var verse: VerseID { VerseID(rawValue: verseRaw) }

    var range: WordRange { WordRange(first: firstWord, last: lastWord) }

    var color: HighlightColor { HighlightColor(rawValue: colorRaw) ?? .yellow }

    var mark: WordMark { WordMark(range: range, color: color) }
}

extension WordHighlight {
    /// Whether word highlights go up to the server: migration
    /// 20261130000000 (public.word_highlights) ran 30 November 2026. A
    /// switch so they could wait on the device; they keep their own push
    /// cursor (`SyncService`). Android: `WordHighlights.SYNCS`.
    static let syncs = true
}
