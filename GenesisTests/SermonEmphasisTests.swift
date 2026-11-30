import Foundation
import Testing
@testable import Genesis

/// Bold, italic and underline in church sermon outlines, against the cases
/// the web and Android read too (supabase/functions/_shared/fixtures/emphasis.json).
@Suite("Sermon emphasis")
struct SermonEmphasisTests {
    private static func cases() throws -> [[String: Any]] {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("supabase/functions/_shared/fixtures/emphasis.json")
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        return object?["cases"] as? [[String: Any]] ?? []
    }

    private static func flags(_ run: SermonEmphasis.Run) -> String {
        (run.bold ? "b" : "") + (run.italic ? "i" : "") + (run.underline ? "u" : "")
    }

    @Test func sharedCases() throws {
        let cases = try Self.cases()
        #expect(cases.count >= 10)
        for item in cases {
            let name = item["name"] as? String ?? ""
            let text = item["text"] as? String ?? ""
            let expected = (item["runs"] as? [[Any]] ?? []).map { "\($0[0] as? String ?? "")|\($0[1] as? String ?? "")" }
            let actual = SermonEmphasis.runs(text).map { "\($0.text)|\(Self.flags($0))" }
            #expect(actual == expected, "\(name)")
            #expect(SermonEmphasis.plain(text) == (item["runs"] as? [[Any]] ?? []).map { $0[0] as? String ?? "" }.joined(), "\(name)")
        }
    }

    @Test func copyLeavesTheMarksOut() {
        let blocks: [SermonBlock] = [.paragraph(id: "p", text: "**Label:** we *rest*")]
        #expect(SermonOutline.copyText(blocks) == "Label: we rest")
    }
}
