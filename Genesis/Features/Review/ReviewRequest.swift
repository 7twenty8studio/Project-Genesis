import OSLog
import StoreKit
import UIKit

/// Asks Apple for its rating prompt in the window scene the person is
/// using right now: the one holding the key window (an iPad or the open
/// Duo can have several scenes in the foreground), else the active one.
/// Apple decides whether anything appears and never says whether it did:
/// nothing shows when In-App Ratings & Reviews is off on the device, in
/// TestFlight, or after Apple's yearly limit (VRS-27).
@MainActor
enum ReviewRequest {
    private static let log = Logger(subsystem: "com.7twenty8studio.versely", category: "review")

    /// Returns what was asked, for Settings › Developer and the Xcode console.
    @discardableResult
    static func show() -> String {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let keyScene = scenes.first { scene in scene.windows.contains { $0.isKeyWindow } }
        guard let scene = keyScene
            ?? scenes.first(where: { $0.activationState == .foregroundActive })
            ?? scenes.first else {
            log.error("Rating prompt not asked: no window scene")
            return "No window scene, so Apple wasn't asked."
        }
        AppStore.requestReview(in: scene)
        let summary = "Asked Apple in \(describe(scene)) (\(scenes.count) scene\(scenes.count == 1 ? "" : "s"), key window: \(keyScene != nil ? "yes" : "no"))."
        log.notice("\(summary, privacy: .public)")
        return summary
    }

    private static func describe(_ scene: UIWindowScene) -> String {
        switch scene.activationState {
        case .foregroundActive: "the active window"
        case .foregroundInactive: "an inactive window"
        case .background: "a background window"
        case .unattached: "an unattached window"
        @unknown default: "a window"
        }
    }
}
