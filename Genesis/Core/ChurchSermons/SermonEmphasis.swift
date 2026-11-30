import Foundation

/// Bold, italic and underline in a church sermon's outline: "**bold**",
/// "*italic*" and "__underline__" in headings, paragraphs and list items.
/// The same reading as the web (web/src/lib/emphasis.ts) and Android
/// (`SermonEmphasis`), with shared cases in
/// supabase/functions/_shared/fixtures/emphasis.json. Pure: it only decides
/// how words look and never changes a word.
enum SermonEmphasis {
    struct Run: Hashable, Sendable {
        var text: String
        var bold = false
        var italic = false
        var underline = false
    }

    private enum Mark: String {
        case bold = "**"
        case underline = "__"
        case italic = "*"

        var length: Int { rawValue.count }
    }

    /// The text in runs. A mark pair counts when it's on one line, the words
    /// inside don't start or end with a space, and it isn't inside a word
    /// ("2*3*4", "snake__case"); marks of different kinds may nest. Anything
    /// else stays as typed.
    static func runs(_ text: String) -> [Run] {
        var out: [Run] = []
        parse(Array(text), style: Run(text: ""), into: &out)
        return out
    }

    /// The words without the marks (Copy, menus, section names).
    static func plain(_ text: String) -> String {
        runs(text).map(\.text).joined()
    }

    /// The text with its looks, for `Text` (blanks are laid over it by `HandoutText`).
    static func attributed(_ text: String) -> AttributedString {
        runs(text).reduce(into: AttributedString()) { out, run in
            out += attributed(run)
        }
    }

    static func attributed(_ run: Run) -> AttributedString {
        var piece = AttributedString(run.text)
        var intent: InlinePresentationIntent = []
        if run.bold { intent.insert(.stronglyEmphasized) }
        if run.italic { intent.insert(.emphasized) }
        if !intent.isEmpty { piece.inlinePresentationIntent = intent }
        if run.underline { piece.underlineStyle = .single }
        return piece
    }

    // MARK: Reading

    private static func isWord(_ c: Character) -> Bool { c.isLetter || c.isNumber }

    private static func markAt(_ chars: [Character], at i: Int) -> Mark? {
        guard i < chars.count else { return nil }
        if chars[i] == "*", i + 1 < chars.count, chars[i + 1] == "*" { return .bold }
        if chars[i] == "_", i + 1 < chars.count, chars[i + 1] == "_" { return .underline }
        if chars[i] == "*" { return .italic }
        return nil
    }

    private static func starts(_ chars: [Character], with mark: Mark, at i: Int) -> Bool {
        let m = Array(mark.rawValue)
        guard i + m.count <= chars.count else { return false }
        return Array(chars[i..<(i + m.count)]) == m
    }

    /// Where the pair opened at `open` closes, or nil.
    private static func closing(_ chars: [Character], open: Int, mark: Mark) -> Int? {
        if open > 0, isWord(chars[open - 1]) { return nil }
        let start = open + mark.length
        guard start < chars.count, !chars[start].isWhitespace else { return nil }
        var j = start
        while j < chars.count {
            if chars[j] == "\n" { return nil }
            guard let here = markAt(chars, at: j) else {
                j += 1
                continue
            }
            let after = j + mark.length
            let closes = j > start && starts(chars, with: mark, at: j) && !chars[j - 1].isWhitespace
                && !(after < chars.count && isWord(chars[after]))
            // A pair of another kind inside is read whole ("*a **b** c*"); stars that can't open one may close this one ("***Both***").
            let inner = here == mark ? nil : closing(chars, open: j, mark: here)
            if closes, inner == nil { return j }
            j = inner.map { $0 + here.length } ?? j + here.length
        }
        return nil
    }

    private static func parse(_ chars: [Character], style: Run, into out: inout [Run]) {
        var plain = ""
        func add(_ words: String, _ look: Run) {
            guard !words.isEmpty else { return }
            if let last = out.last, last.bold == look.bold, last.italic == look.italic, last.underline == look.underline {
                out[out.count - 1].text += words
            } else {
                out.append(Run(text: words, bold: look.bold, italic: look.italic, underline: look.underline))
            }
        }
        var i = 0
        while i < chars.count {
            let found = markAt(chars, at: i)
            if let found, let close = closing(chars, open: i, mark: found) {
                add(plain, style)
                plain = ""
                var inner = style
                switch found {
                case .bold: inner.bold = true
                case .italic: inner.italic = true
                case .underline: inner.underline = true
                }
                parse(Array(chars[(i + found.length)..<close]), style: inner, into: &out)
                i = close + found.length
            } else {
                let step = found?.length ?? 1
                plain += String(chars[i..<min(chars.count, i + step)])
                i += step
            }
        }
        add(plain, style)
    }
}
