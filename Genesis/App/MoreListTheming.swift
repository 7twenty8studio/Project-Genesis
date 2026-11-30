import SwiftUI
import UIKit

/// When the tab bar runs out of room (the sideways tab bar on the open Duo,
/// iPad split views), iOS moves the last tabs into its own "More" list. That
/// list is UIKit's `moreNavigationController`, which SwiftUI can't style, so
/// it stayed system white whatever the theme. This invisible view finds the
/// tab bar controller around it and gives the More list (its page, rows,
/// separators and bar) the theme's colours, again whenever the theme changes.
struct MoreListTheming: UIViewRepresentable {
    let palette: ThemePalette

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.isUserInteractionEnabled = false
        view.isHidden = true
        view.palette = palette
        return view
    }

    func updateUIView(_ view: ProbeView, context: Context) {
        view.palette = palette
        view.apply()
    }

    final class ProbeView: UIView {
        var palette: ThemePalette?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            apply()
        }

        func apply() {
            // The tab bar controller is built alongside this view; look once
            // it's in the window.
            Task { @MainActor [weak self] in
                guard let self, let palette = self.palette,
                      let root = self.window?.rootViewController,
                      let tabs = MoreListStyler.tabBarController(in: root) else { return }
                MoreListStyler.style(tabs.moreNavigationController, palette: palette)
            }
        }
    }
}

@MainActor
enum MoreListStyler {
    /// The first tab bar controller under `controller` (the app's TabView).
    static func tabBarController(in controller: UIViewController) -> UITabBarController? {
        if let tabs = controller as? UITabBarController { return tabs }
        for child in controller.children {
            if let tabs = tabBarController(in: child) { return tabs }
        }
        return nil
    }

    static func style(_ more: UINavigationController, palette: ThemePalette) {
        more.overrideUserInterfaceStyle = palette.isDark ? .dark : .light
        more.view.backgroundColor = palette.uiBackground
        more.view.tintColor = palette.uiAccent

        let bar = UINavigationBarAppearance()
        bar.configureWithTransparentBackground()
        bar.titleTextAttributes = [.foregroundColor: palette.uiText]
        bar.largeTitleTextAttributes = [.foregroundColor: palette.uiText]
        more.navigationBar.standardAppearance = bar
        more.navigationBar.scrollEdgeAppearance = bar
        more.navigationBar.compactAppearance = bar
        more.navigationBar.tintColor = palette.uiAccent

        guard let list = more.viewControllers.first,
              let table = firstTable(in: list.view) else { return }
        list.view.backgroundColor = palette.uiBackground
        table.backgroundColor = palette.uiBackground
        table.separatorColor = palette.uiSeparator
        table.tintColor = palette.uiAccent

        // Rows are made by UIKit's own list; a delegate in front of it colours
        // each one as it appears and passes everything else through.
        let rows: MoreListRowStyler
        if let current = table.delegate as? MoreListRowStyler {
            rows = current
        } else {
            rows = MoreListRowStyler(original: table.delegate)
            objc_setAssociatedObject(table, &MoreListRowStyler.key, rows, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            table.delegate = rows
        }
        rows.palette = palette
        for cell in table.visibleCells { rows.style(cell) }
    }

    private static func firstTable(in view: UIView) -> UITableView? {
        if let table = view as? UITableView { return table }
        for subview in view.subviews {
            if let table = firstTable(in: subview) { return table }
        }
        return nil
    }
}

/// Sits in front of the More list's own table delegate: styles each row in
/// `willDisplay`, forwards every other call (selection, editing) to UIKit's.
@MainActor
final class MoreListRowStyler: NSObject, UITableViewDelegate {
    static var key: UInt8 = 0

    nonisolated(unsafe) private weak var original: (any UITableViewDelegate)?
    var palette: ThemePalette?

    init(original: (any UITableViewDelegate)?) {
        self.original = original
        super.init()
    }

    func style(_ cell: UITableViewCell) {
        guard let palette else { return }
        cell.backgroundColor = palette.uiBackground
        cell.contentView.backgroundColor = .clear
        cell.tintColor = palette.uiAccent
        cell.textLabel?.textColor = palette.uiText
        let selected = UIView()
        selected.backgroundColor = palette.uiSurface
        cell.selectedBackgroundView = selected
    }

    func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        original?.tableView?(tableView, willDisplay: cell, forRowAt: indexPath)
        style(cell)
    }

    nonisolated override func responds(to aSelector: Selector!) -> Bool {
        super.responds(to: aSelector) || (original?.responds(to: aSelector) ?? false)
    }

    nonisolated override func forwardingTarget(for aSelector: Selector!) -> Any? {
        if let original, original.responds(to: aSelector) { return original }
        return super.forwardingTarget(for: aSelector)
    }
}
