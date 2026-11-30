import StoreKit
import UIKit

/// Asks Apple for its rating prompt in the window scene the person is
/// using right now (the active one on an iPad with several windows, and
/// over any sheet). Apple decides whether anything appears and never says
/// whether it did: nothing shows when In-App Ratings & Reviews is off on
/// the device, in TestFlight, or after Apple's yearly limit (VRS-27).
@MainActor
enum ReviewRequest {
    static func show() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive })
            ?? scenes.first(where: { $0.activationState == .foregroundInactive })
            ?? scenes.first else { return }
        AppStore.requestReview(in: scene)
    }
}
