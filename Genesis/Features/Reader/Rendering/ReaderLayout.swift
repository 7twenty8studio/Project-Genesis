import UIKit

/// Resolved geometry and style for laying out reader text. Equatable, so the
/// page and scroll views know when to re-layout.
struct ReaderLayout: Equatable {
    var size: CGSize
    var safeArea: UIEdgeInsets
    var style: ReaderStyle
    var margins: ReaderMargins
    /// Two pages show side by side (a spread), so Leather Bound shows its
    /// open book; otherwise a wide area shows one page (`LeatherBound.Art`).
    var openBook = true

    /// The whole reading area when this layout is one page of a two-page
    /// spread (`spreadPage`), so a scene drawn across both pages is measured
    /// as it's drawn; nil otherwise.
    var sceneArea: CGSize? = nil
    /// Where this page starts along that area (0, or half its width for
    /// the right page of a spread).
    var sceneOffsetX: CGFloat = 0

    /// Space above and below the text for the running head and page footer.
    /// Tall enough that the floating reader controls (shown on a tap) sit
    /// in the margin above the first line rather than over it.
    static let headHeight: CGFloat = 56
    static let footHeight: CGFloat = 36
    /// The running head's and footer's height, and where the running head
    /// sits under the top of the safe area.
    static let chromeLabelHeight: CGFloat = 20
    static let headOffset: CGFloat = 10

    var textInsets: UIEdgeInsets {
        let side = margins.inset(forWidth: size.width)
        return UIEdgeInsets(
            top: max(safeArea.top + Self.headHeight, headerY + Self.headHeight - Self.headOffset),
            left: max(side + safeArea.left, sceneTextRoom.left),
            bottom: max(safeArea.bottom + Self.footHeight, size.height - footerY + Self.footHeight - 28) + sceneFootRoom,
            right: max(side + safeArea.right, sceneTextRoom.right)
        )
    }

    /// Where the running head's label goes: under the top of the safe area,
    /// or in Leather Bound's open book under the rules at the top of the
    /// pages (`LeatherBound.headTop`).
    var headerY: CGFloat {
        let standard = safeArea.top + Self.headOffset
        guard style.theme.scene == .leather,
              let top = LeatherBound.headTop(in: sceneArea ?? size, safeTop: safeArea.top, safeBottom: safeArea.bottom, openBook: openBook) else { return standard }
        return max(standard, top)
    }

    /// Where the footer's label goes: above the bottom of the safe area, or
    /// in Leather Bound's open book above the rules at the foot of the pages.
    var footerY: CGFloat {
        let standard = size.height - safeArea.bottom - 28
        guard style.theme.scene == .leather,
              let limit = LeatherBound.footLimit(in: sceneArea ?? size, safeTop: safeArea.top, safeBottom: safeArea.bottom, openBook: openBook) else { return standard }
        return min(standard, limit - Self.chromeLabelHeight)
    }

    /// Leather Bound keeps the words on its cream page: off the gilt
    /// fore-edge, and inside the iPad open book's printed frame and clear of
    /// its gutter (`LeatherBound.textRoom`).
    var sceneTextRoom: (left: CGFloat, right: CGFloat) {
        guard style.theme.scene == .leather else { return (0, 0) }
        return LeatherBound.textRoom(
            in: sceneArea ?? size,
            columns: sceneOffsetX...(sceneOffsetX + size.width),
            safeTop: safeArea.top,
            safeBottom: safeArea.bottom,
            openBook: openBook
        )
    }

    /// Forest, Ocean and Hearth keep the last lines above their swells and
    /// fire (`ThemeScene.footRoom`).
    var sceneFootRoom: CGFloat {
        style.theme.scene?.footRoom(in: size, safeBottom: safeArea.bottom, footHeight: Self.footHeight) ?? 0
    }

    /// The area one page of text may fill.
    var pageTextSize: CGSize {
        let insets = textInsets
        return CGSize(
            width: max(0, size.width - insets.left - insets.right),
            height: max(0, size.height - insets.top - insets.bottom)
        )
    }
}

/// A chapter split into pages for the current layout.
struct PaginatedChapter {
    let built: BuiltChapter
    let pages: [NSRange]

    var id: ChapterID { built.chapter.id }

    func pageIndex(containing verse: VerseID) -> Int {
        guard let offset = built.verseOffsets[verse] else { return 0 }
        return pages.firstIndex { NSLocationInRange(offset, $0) } ?? 0
    }

    func firstVerse(onPage index: Int) -> VerseID? {
        guard pages.indices.contains(index) else { return nil }
        return built.verse(atOffset: pages[index].location)
    }

    /// The first verse that begins on a page, so jumping back to it lands on
    /// this same page. Falls back to the verse continued from the page before.
    func anchorVerse(onPage index: Int) -> VerseID? {
        guard pages.indices.contains(index) else { return nil }
        let page = pages[index]
        let starting = built.verseOffsets
            .filter { NSLocationInRange($0.value, page) }
            .min { $0.value < $1.value }?
            .key
        return starting ?? firstVerse(onPage: index)
    }
}
