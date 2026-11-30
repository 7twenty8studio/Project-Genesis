import SwiftUI

/// The moment after a purchase: the seal settles in with a thank-you. A new
/// Founder can open Leather Bound at once and is asked, once, whether to be
/// thanked by name (off unless they say yes).
struct SupportThanksView: View {
    let product: SupportProduct

    @Environment(SupporterService.self) private var supporters
    @Environment(ReaderSettings.self) private var settings
    @Environment(AuthService.self) private var auth
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var name = ""
    @State private var error: String?
    @State private var saved = false

    private var level: SupporterLevel { product == .founder ? .founder : .supporter }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    SupporterSeal(level: level, size: 140)
                        .scaleEffect(shown || reduceMotion ? 1 : 0.86)
                        .opacity(shown ? 1 : 0)
                        .padding(.top, 24)
                    if product == .founder {
                        Text("Welcome, Founder!")
                            .font(.title2.weight(.semibold))
                        Text("Thank you for helping Versely grow. Your gold seal, Leather Bound and the Founders' app icon are yours.")
                            .multilineTextAlignment(.center)
                            .foregroundStyle(palette.secondaryText)
                        Button {
                            settings.preferences.theme = .leather
                            dismiss()
                        } label: {
                            Text("Read in Leather Bound")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(palette.accent)
                        .accessibilityIdentifier("support.thanks.leather")
                        if auth.isSignedIn, !supporters.choices.thankYou {
                            thankYouAsk
                        }
                    } else {
                        Text("Thank you!")
                            .font(.title2.weight(.semibold))
                        Text("Your tip helps keep Versely growing. The copper Supporter's seal is yours.")
                            .multilineTextAlignment(.center)
                            .foregroundStyle(palette.secondaryText)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .themedScreen()
            .foregroundStyle(palette.text)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                        .accessibilityIdentifier("support.thanks.done")
                }
            }
        }
        .onAppear {
            name = ThankYouName.suggestion(from: auth.user?.name)
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : Motion.easeOut(0.45)) { shown = true }
        }
    }

    /// The Thank You list, asked once here; off unless they choose it.
    private var thankYouAsk: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Would you like your name in the Founders' Thank You list?")
                .font(.headline)
            Text("It's off unless you add your name. You can change this any time in Support Versely.")
                .font(.footnote)
                .foregroundStyle(palette.secondaryText)
            if saved {
                Label("Your name is on the list. Thank you!", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(palette.accent)
            } else {
                TextField("Name to show, like Maria G.", text: $name)
                    .textContentType(.name)
                    .padding(10)
                    .background(palette.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityIdentifier("support.thanks.name")
                if let error {
                    Text(error).font(.footnote).foregroundStyle(.red)
                }
                Button("Add My Name") { add() }
                    .buttonStyle(.bordered)
                    .tint(palette.accent)
                    .disabled(ThankYouName.cleaned(name) == nil)
                    .accessibilityIdentifier("support.thanks.addName")
            }
        }
        .padding(16)
        .background(palette.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func add() {
        guard let cleaned = ThankYouName.cleaned(name) else { return }
        error = nil
        Task {
            do {
                try await supporters.setChoices(showInGroups: supporters.choices.showInGroups, thankYou: true, thankYouName: cleaned)
                withAnimation(Motion.change(reduceMotion: reduceMotion)) { saved = true }
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
