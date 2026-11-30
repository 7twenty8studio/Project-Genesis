import SwiftUI

/// Settings › Support Versely (VRS-26): the Founder's pass (one time) and
/// three tips, bought through the App Store; the person's seal, and what they
/// choose to show (both off until they turn them on). Separate from Premium.
struct SupportVerselyView: View {
    /// Presented from the reader's theme picker: shows a Done button.
    var isSheet = false

    @Environment(SupporterService.self) private var supporters
    @Environment(AuthService.self) private var auth
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var message: String?
    @State private var thanked: SupportProduct?
    @State private var showsAccount = false

    var body: some View {
        List {
            ThemedRows {
                Section {
                    SupportHero(level: supporters.level, seals: supporters.shownSeals, choices: supporters.choices)
                }
                .listRowBackground(palette.surface)

                Section {
                    FounderPassCard(isFounder: supporters.isFounder, price: supporters.displayPrice(.founder), isPurchasing: supporters.isPurchasing) {
                        Task { await buy(.founder) }
                    }
                } header: {
                    Text("Founder's Pass")
                } footer: {
                    Text("One payment, yours for good. Thank you for helping Versely grow.")
                }
                .listRowBackground(palette.surface)

                Section {
                    ForEach(SupportProduct.tips) { tip in
                        TipRow(tip: tip, price: supporters.displayPrice(tip), isPurchasing: supporters.isPurchasing) {
                            Task { await buy(tip) }
                        }
                    }
                } header: {
                    Text("Leave a Tip")
                } footer: {
                    Text("Any tip gives you the copper Supporter's seal. Tips are a thank-you and can be given as often as you like.")
                }
                .listRowBackground(palette.surface)

                if supporters.canChooseSeal {
                    SealChoiceSection()
                }

                if supporters.level != nil {
                    SupporterChoicesSection(showsAccount: $showsAccount)
                }

                Section {
                    NavigationLink {
                        FoundersThankYouView()
                    } label: {
                        Label("Founders' Thank You", systemImage: "heart.text.square")
                    }
                    .accessibilityIdentifier("support.thankYouList")
                    Button {
                        Task { await restore() }
                    } label: {
                        Label("Restore Purchases", systemImage: "arrow.clockwise")
                    }
                    .accessibilityIdentifier("support.restore")
                } footer: {
                    Text("Payments go through the App Store. The Founder's pass and tips are separate from Versely Premium: Premium doesn't include them, and they don't include Premium.")
                }
                .listRowBackground(palette.surface)
            }
        }
        .themedScreen()
        .foregroundStyle(palette.text)
        .navigationTitle("Support Versely")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isSheet {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                        .accessibilityIdentifier("support.done")
                }
            }
        }
        .alert("Support Versely", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
        .sheet(item: $thanked) { product in
            SupportThanksView(product: product)
        }
        .sheet(isPresented: $showsAccount) { AccountView() }
    }

    private func buy(_ product: SupportProduct) async {
        switch await supporters.purchase(product) {
        case let .purchased(product):
            thanked = product
        case .pending:
            message = String(localized: "Your purchase is waiting for approval. Your seal appears once it's approved.")
        case .cancelled:
            break
        case let .failed(reason):
            message = reason
        }
    }

    private func restore() async {
        if await supporters.restore() {
            message = String(localized: "Your seal is back. Thank you for supporting Versely.")
        } else {
            message = String(localized: "No Founder's pass or tips were found for this Apple Account.")
        }
    }
}

/// The top of the screen: the person's seal and a thank-you, or a few words
/// on why support helps.
private struct SupportHero: View {
    let level: SupporterLevel?
    /// The seals shown (both, gold first, for a Founder who tipped and
    /// chose to show both).
    let seals: [SupporterLevel]
    let choices: SupporterChoices
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 10) {
            if let level {
                SupporterSeals(levels: seals.isEmpty ? [level] : seals, size: seals.count > 1 ? 72 : 88)
                Group {
                    if level == .founder {
                        Text("Thank you, Founder.")
                    } else {
                        Text("Thank you for supporting Versely.")
                    }
                }
                .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
                if let since = level == .founder ? choices.founderSince : choices.supporterSince {
                    Text("Since \(since.formatted(date: .long, time: .omitted))")
                        .font(.footnote)
                        .foregroundStyle(palette.secondaryText)
                }
            } else {
                HStack(spacing: -10) {
                    SupporterSeal(level: .supporter, size: 52)
                    SupporterSeal(level: .founder, size: 64)
                }
                .accessibilityHidden(true)
                Text("Help keep Versely growing.")
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
                Text("Versely is made by a small studio. Every Bible we can offer free stays free for everyone. If Versely has been a blessing to you, you can help it grow.")
                    .font(.subheadline)
                    .foregroundStyle(palette.secondaryText)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }
}

/// The Founder's pass: what it gives, Leather Bound's picture, and the button.
private struct FounderPassCard: View {
    let isFounder: Bool
    let price: String
    let isPurchasing: Bool
    let buy: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                SupporterSeal(level: .founder, size: 52)
                VStack(alignment: .leading, spacing: 6) {
                    perk(Text("The gold Founder's seal"))
                    perk(Text("Leather Bound, a reading theme only for Founders, with gentle candlelight"))
                    perk(Text("The Founders' app icon"))
                    perk(Text("Your name in the Founders' Thank You list, if you'd like"))
                }
            }
            LeatherPreview()
            if isFounder {
                Label("You're a Founder. Thank you!", systemImage: "checkmark.seal.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.accent)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("support.founder.owned")
            } else {
                Button(action: buy) {
                    Text("Become a Founder for \(price)")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.accent)
                .disabled(isPurchasing)
                .accessibilityIdentifier("support.founder.buy")
            }
        }
        .padding(.vertical, 6)
    }

    private func perk(_ text: Text) -> some View {
        Label {
            text.font(.subheadline)
        } icon: {
            Image(systemName: "checkmark")
                .font(.caption.weight(.bold))
                .foregroundStyle(palette.accent)
        }
    }
}

/// A glimpse of Leather Bound: the page's top corner with its gilt edge.
private struct LeatherPreview: View {
    var body: some View {
        Image(LeatherBound.tallName)
            .resizable()
            .scaledToFill()
            .frame(height: 120)
            .frame(maxWidth: .infinity)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(alignment: .bottomLeading) {
                Text("Leather Bound")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(red: 0.17, green: 0.13, blue: 0.09))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(10)
            }
            .accessibilityElement()
            .accessibilityLabel("Leather Bound theme preview")
    }
}

private struct TipRow: View {
    let tip: SupportProduct
    let price: String
    let isPurchasing: Bool
    let buy: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        HStack {
            Label(tip.title, systemImage: tip.symbol)
            Spacer()
            Button(price, action: buy)
                .buttonStyle(.bordered)
                .tint(palette.accent)
                .disabled(isPurchasing)
                .accessibilityLabel(Text(verbatim: "\(tip.title), \(price)"))
        }
        .accessibilityIdentifier("support.tip.\(tip.rawValue.split(separator: ".").last ?? "")")
    }
}

/// What a supporter chooses to show: their seal in their groups, and (for
/// Founders) their name in the Thank You list. Both off by default.
struct SupporterChoicesSection: View {
    @Binding var showsAccount: Bool
    @Environment(SupporterService.self) private var supporters
    @Environment(AuthService.self) private var auth
    @Environment(\.palette) private var palette
    @State private var name = ""
    @State private var error: String?
    @State private var isSaving = false

    var body: some View {
        Section {
            if auth.isSignedIn {
                Toggle("Show My Seal in My Groups", isOn: Binding(
                    get: { supporters.choices.showInGroups },
                    set: { on in save(showInGroups: on, thankYou: supporters.choices.thankYou, name: supporters.choices.thankYouName) }
                ))
                .tint(palette.accent)
                .disabled(isSaving)
                .accessibilityIdentifier("support.showInGroups")
                if supporters.isFounder {
                    Toggle("Thank Me by Name", isOn: Binding(
                        get: { supporters.choices.thankYou },
                        set: { on in
                            if on, ThankYouName.cleaned(name) == nil {
                                error = String(localized: "Type the name to show first.")
                                return
                            }
                            save(showInGroups: supporters.choices.showInGroups, thankYou: on, name: ThankYouName.cleaned(name))
                        }
                    ))
                    .tint(palette.accent)
                    .disabled(isSaving)
                    .accessibilityIdentifier("support.thankYou")
                    TextField("Name to show, like Maria G.", text: $name)
                        .textContentType(.name)
                        .submitLabel(.done)
                        .onSubmit {
                            if supporters.choices.thankYou {
                                save(showInGroups: supporters.choices.showInGroups, thankYou: true, name: ThankYouName.cleaned(name))
                            }
                        }
                        .onChange(of: name) { _, value in
                            if value.count > ThankYouName.maxLength { name = String(value.prefix(ThankYouName.maxLength)) }
                        }
                        .accessibilityIdentifier("support.thankYouName")
                }
            } else {
                Button("Sign In to Choose", systemImage: "person.crop.circle") { showsAccount = true }
            }
        } header: {
            Text("Your Seal")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if let error {
                    Text(error).foregroundStyle(.red)
                }
                if supporters.isFounder {
                    Text("Both are off until you turn them on. Your seal shows beside your name in your groups' member lists, and the Thank You list shows only the name you type here.")
                } else {
                    Text("Off until you turn it on. Your seal shows beside your name in your groups' member lists.")
                }
            }
        }
        .listRowBackground(palette.surface)
        .onAppear {
            if name.isEmpty {
                name = supporters.choices.thankYouName ?? ThankYouName.suggestion(from: auth.user?.name)
            }
        }
    }

    private func save(showInGroups: Bool, thankYou: Bool, name: String?) {
        isSaving = true
        error = nil
        Task {
            defer { isSaving = false }
            do {
                try await supporters.setChoices(showInGroups: showInGroups, thankYou: thankYou, thankYouName: name)
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
