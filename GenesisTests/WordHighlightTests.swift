import Foundation
import Testing
@testable import Genesis

/// Highlights on part of a verse, against the cases Android tests too
/// (supabase/functions/_shared/fixtures/word_highlights.json, WordHighlightsTest.kt).
struct WordHighlightTests {
    private static func fixture() throws -> [String: Any] {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("supabase/functions/_shared/fixtures/word_highlights.json")
        let data = try Data(contentsOf: url)
        let object = try JSONSerialization.jsonObject(with: data)
        return object as? [String: Any] ?? [:]
    }

    private static func marks(_ value: Any?) -> [WordMark] {
        (value as? [[Any]] ?? []).compactMap { item in
            guard item.count == 3,
                  let first = (item[0] as? NSNumber)?.intValue,
                  let last = (item[1] as? NSNumber)?.intValue,
                  let raw = item[2] as? String,
                  let color = HighlightColor(rawValue: raw) else { return nil }
            return WordMark(range: WordRange(first: first, last: last), color: color)
        }
    }

    @Test func countsWordsAsAndroidDoes() throws {
        let cases = try Self.fixture()["words"] as? [[String: Any]] ?? []
        #expect(!cases.isEmpty)
        for item in cases {
            let text = item["text"] as? String ?? ""
            let expected = item["words"] as? [String] ?? []
            #expect(WordPositions.words(in: text) == expected, "\(text)")
        }
    }

    @Test func copiesTheWordsVerbatim() throws {
        let cases = try Self.fixture()["text"] as? [[String: Any]] ?? []
        #expect(!cases.isEmpty)
        for item in cases {
            let text = item["text"] as? String ?? ""
            let first = (item["first"] as? NSNumber)?.intValue ?? 0
            let last = (item["last"] as? NSNumber)?.intValue ?? 0
            let expected = item["expect"] as? String
            #expect(WordPositions.text(of: WordRange(first: first, last: last), in: text) == expected, "\(text)")
        }
    }

    @Test func paintsOverExistingMarks() throws {
        let cases = try Self.fixture()["paint"] as? [[String: Any]] ?? []
        #expect(!cases.isEmpty)
        for item in cases {
            let name = item["name"] as? String ?? ""
            let bounds = (item["range"] as? [NSNumber] ?? []).map { $0.intValue }
            let range = WordRange(first: bounds.first ?? 0, last: bounds.last ?? 0)
            let color = (item["color"] as? String).flatMap(HighlightColor.init(rawValue:))
            let result = WordMarks.applying(color, to: range, over: Self.marks(item["existing"]))
            #expect(result == Self.marks(item["expect"]), "\(name)")
        }
    }

    @Test func splitsASelectionIntoVerses() throws {
        let cases = try Self.fixture()["perVerse"] as? [[String: Any]] ?? []
        #expect(!cases.isEmpty)
        for item in cases {
            let name = item["name"] as? String ?? ""
            let start = (item["start"] as? [NSNumber] ?? []).map { $0.intValue }
            let end = (item["end"] as? [NSNumber] ?? []).map { $0.intValue }
            let verses = (item["verses"] as? [[NSNumber]] ?? []).map { (verse: VerseID(rawValue: $0[0].intValue), words: $0[1].intValue) }
            // Chosen backwards (dragging up) gives the same words.
            let selection = WordSelection(
                anchor: WordPoint(verse: VerseID(rawValue: end[0]), word: end[1]),
                focus: WordPoint(verse: VerseID(rawValue: start[0]), word: start[1])
            )
            let result = selection.perVerse(verses).map { [$0.verse.rawValue, $0.range.first, $0.range.last] }
            let expected = (item["expect"] as? [[NSNumber]] ?? []).map { $0.map { $0.intValue } }
            #expect(result == expected, "\(name)")
        }
    }

    @Test func wordRangesMovePastFootnoteMarkers() {
        // "In the beginning": markers of one letter at offset 3 ("the") and 16 (the end).
        let markers = [(offset: 16, length: 1), (offset: 3, length: 1)]
        let words = WordPositions.ranges(in: "In the beginning")
        let placed = words.map { ChapterTextBuilder.shifted($0, by: markers, from: 100) }
        #expect(placed == [
            NSRange(location: 100, length: 2),
            NSRange(location: 104, length: 3),
            NSRange(location: 108, length: 9),
        ])
        // A marker inside a word makes it one character longer.
        let inside = ChapterTextBuilder.shifted(NSRange(location: 7, length: 9), by: [(offset: 10, length: 2)], from: 0)
        #expect(inside == NSRange(location: 7, length: 11))
    }

    @Test func selectionOrdersItsEnds() {
        let later = WordPoint(verse: VerseID(rawValue: 1_001_002), word: 0)
        let earlier = WordPoint(verse: VerseID(rawValue: 1_001_001), word: 7)
        let selection = WordSelection(anchor: later, focus: earlier)
        #expect(selection.start == earlier)
        #expect(selection.end == later)
        #expect(selection.contains(WordPoint(verse: VerseID(rawValue: 1_001_001), word: 9)))
        #expect(!selection.contains(WordPoint(verse: VerseID(rawValue: 1_001_002), word: 1)))
    }

    @Test func aWordSelectionKeepsThePageStill() {
        let action = ReaderTap.action(
            x: 2, pageWidth: 390, leftMargin: 28, rightMargin: 28,
            verse: VerseID(rawValue: 1_001_001), isSelecting: true, isSelectingWords: true,
            turnsPages: true, leftHanded: false
        )
        #expect(action == .clearSelection)
    }
}
