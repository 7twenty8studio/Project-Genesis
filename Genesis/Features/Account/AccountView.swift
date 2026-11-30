import AuthenticationServices
import SwiftUI

/// Sign in, sign up or stay a guest; when signed in, sync status and sign out.
struct AccountView: View {
    @Environment(AuthService.self) private var auth
    @Environment(SyncService.self) private var sync
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let user = auth.user {
                    SignedInView(user: user)
                } else {
                    SignInView()
                }
            }
            .themedScreen()
            .navigationTitle("Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(palette.colorScheme, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("Account")
                        .font(.headline)
                        .foregroundStyle(palette.text)
                        .accessibilityAddTraits(.isHeader)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                        .accessibilityIdentifier("account.done")
                }
            }
        }
        // The sheet's own controls follow the theme's page, light or dark,
        // so nothing is drawn black on a dark page (or white on a light one).
        .themedColorScheme()
    }
}

// MARK: - Signed out

private struct SignInView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case signIn, createAccount
        var id: String { rawValue }
        var title: String { self == .signIn ? String(localized: "Sign In") : String(localized: "Create Account") }
    }

    @Environment(AuthService.self) private var auth
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var mode: Mode = .signIn
    @State private var email = ""
    @State private var password = ""
    @State private var appleNonce = ""
    @FocusState private var focused: Field?

    private enum Field { case email, password }

    private var canSubmit: Bool {
        email.contains("@") && password.count >= 6 && !auth.isWorking
    }

    var body: some View {
        Form {
            ThemedRows {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Keep your notes safe")
                            .font(.system(.title2, design: .serif, weight: .semibold))
                        Text("Sign in to back up your highlights, notes, reading plans and prayers, and see them on all your devices. Everything also works without an account.")
                            .font(.subheadline)
                            .foregroundStyle(palette.secondaryText)
                    }
                    .listRowBackground(Color.clear)
                }

                if !auth.isAvailable {
                    Section {
                        Label("Cloud sync isn't set up in this build.", systemImage: "icloud.slash")
                            .foregroundStyle(palette.secondaryText)
                    }
                }

                // Sign in with Apple first, then Google, alike in size and shape
                // (App Store guideline 4.8).
                Section {
                    VStack(spacing: 12) {
                        SignInWithAppleButton(.signIn) { request in
                            let nonce = AppleSignInNonce.random()
                            appleNonce = nonce
                            request.requestedScopes = [.fullName, .email]
                            request.nonce = AppleSignInNonce.sha256(nonce)
                        } onCompletion: { result in
                            handleApple(result)
                        }
                        .signInWithAppleButtonStyle(palette.isDark ? .white : .black)
                        .frame(height: 50)
                        .clipShape(.capsule)
                        .disabled(!auth.isAvailable || auth.isWorking)
                        .accessibilityIdentifier("account.apple")

                        GoogleSignInButton {
                            focused = nil
                            Task { await auth.signInWithGoogle() }
                        }
                        .disabled(!auth.isAvailable || auth.isWorking)
                        .accessibilityIdentifier("account.signInWithGoogle")
                    }
                    .listRowBackground(Color.clear)
                    // A little room above and below keeps the buttons' rounded ends
                    // clear of the section card's own rounded (clipping) corners.
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                }

                Section {
                    SignInModeSwitch(mode: $mode)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())

                    TextField(text: $email, prompt: prompt("Email")) { Text("Email") }
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focused, equals: .email)
                        .submitLabel(.next)
                        .onSubmit { focused = .password }
                        .accessibilityIdentifier("account.email")
                    SecureField(text: $password, prompt: prompt(passwordTitle)) { Text(passwordTitle) }
                        .textContentType(mode == .signIn ? .password : .newPassword)
                        .focused($focused, equals: .password)
                        .submitLabel(.go)
                        .onSubmit(submit)
                        .accessibilityIdentifier("account.password")

                    Button(action: submit) {
                        HStack {
                            Spacer()
                            if auth.isWorking {
                                ProgressView().tint(palette.background)
                            } else {
                                Text(mode.title).bold()
                            }
                            Spacer()
                        }
                    }
                    .buttonStyle(SignInSubmitButtonStyle())
                    .disabled(!canSubmit || !auth.isAvailable)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                    .accessibilityIdentifier("account.submit")

                    if mode == .signIn {
                        Button("Forgot password?") {
                            Task { await auth.sendPasswordReset(email: email) }
                        }
                        .font(.footnote)
                        .foregroundStyle(email.contains("@") ? palette.accent : palette.secondaryText)
                        .disabled(!email.contains("@"))
                    }
                } footer: {
                    if let message = auth.errorMessage {
                        Text(message).foregroundStyle(.red)
                    } else if let message = auth.infoMessage {
                        Text(message).foregroundStyle(palette.secondaryText)
                    }
                }

                Section {
                    Button("Continue as Guest") { dismiss() }
                        .foregroundStyle(palette.accent)
                        .accessibilityIdentifier("account.guest")
                } footer: {
                    Text("As a guest, everything stays on this device. You can sign in any time and your notes will come with you.")
                        .foregroundStyle(palette.secondaryText)
                }
            }
        }
        .onChange(of: auth.isSignedIn) { _, signedIn in
            if signedIn { password = "" }
        }
    }

    private var passwordTitle: LocalizedStringKey {
        mode == .signIn ? "Password" : "Password (6+ characters)"
    }

    /// A text field's placeholder in the theme's secondary colour, readable
    /// on the row's surface in every theme.
    private func prompt(_ title: LocalizedStringKey) -> Text {
        Text(title).foregroundStyle(palette.secondaryText)
    }

    private func submit() {
        guard canSubmit else { return }
        focused = nil
        Task {
            if mode == .signIn {
                await auth.signIn(email: email, password: password)
            } else {
                await auth.signUp(email: email, password: password)
            }
        }
    }

    private func handleApple(_ result: Result<ASAuthorization, Error>) {
        switch result {
        case let .success(authorization):
            guard let token = authorization.appleIdentityToken else {
                auth.errorMessage = String(localized: "Apple didn't return a sign-in token. Please try again.")
                return
            }
            let nonce = appleNonce
            let fullName = authorization.appleFullName
            Task { await auth.signInWithApple(idToken: token, nonce: nonce, fullName: fullName) }
        case let .failure(error):
            if (error as? ASAuthorizationError)?.code == .canceled { return }
            auth.errorMessage = String(localized: "Sign in with Apple isn't available yet: \(error.localizedDescription)")
        }
    }
}

// MARK: - Signed in

private struct SignedInView: View {
    let user: AuthUser

    @Environment(AuthService.self) private var auth
    @Environment(SyncService.self) private var sync
    @Environment(AttachmentTransfers.self) private var attachments
    @Environment(\.palette) private var palette
    @Environment(SupporterService.self) private var supporters
    @State private var confirmSignOut = false
    @State private var showsPasswordChange = false
    @State private var confirmDelete = false

    var body: some View {
        Form {
            ThemedRows {
                Section {
                    LabeledContent("Signed in as") {
                        Text(user.email ?? String(localized: "Apple ID"))
                            .foregroundStyle(palette.secondaryText)
                    }
                    .accessibilityIdentifier("account.signedInAs")
                    // Founder or Supporter (VRS-26).
                    if let level = supporters.level {
                        LabeledContent {
                            HStack(spacing: 6) {
                                SupporterSeals(levels: supporters.shownSeals, size: 22)
                                Text(supporters.held.count > 1 ? String(localized: "Founder and Supporter") : level.title)
                                    .foregroundStyle(palette.secondaryText)
                            }
                        } label: {
                            Text("Supporting Versely")
                        }
                        .accessibilityIdentifier("account.supporter")
                    }
                }

                Section {
                    HStack {
                        Label(statusText, systemImage: statusSymbol)
                            .foregroundStyle(statusColor)
                        Spacer()
                        if sync.status == .syncing { ProgressView() }
                    }
                    Button("Sync Now") {
                        Task { await sync.syncNow() }
                    }
                    .foregroundStyle(sync.status == .syncing ? palette.secondaryText : palette.accent)
                    .disabled(sync.status == .syncing)
                    .accessibilityIdentifier("account.syncNow")
                } header: {
                    Text("Cloud Sync").foregroundStyle(palette.secondaryText)
                } footer: {
                    Text("Highlights, notes, bookmarks, reading plans, prayers and memory verses sync automatically, free. Prayers are private to your account.")
                        .foregroundStyle(palette.secondaryText)
                }

                Section {
                    Button("Change Password", systemImage: "key") { showsPasswordChange = true }
                        .foregroundStyle(palette.accent)
                        .accessibilityIdentifier("account.changePassword")
                    if let message = auth.infoMessage {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(palette.secondaryText)
                    }
                } header: {
                    Text("Security").foregroundStyle(palette.secondaryText)
                } footer: {
                    Text("Signed in with Apple or Google? Setting a password lets you also sign in with your email.")
                        .foregroundStyle(palette.secondaryText)
                }

                Section {
                    Button("Sign Out", role: .destructive) { confirmSignOut = true }
                        .accessibilityIdentifier("account.signOut")
                }

                Section {
                    Button("Delete Account", role: .destructive) { confirmDelete = true }
                        .disabled(auth.isWorking)
                        .accessibilityIdentifier("account.delete")
                    if let error = auth.errorMessage {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                } footer: {
                    Text("Deletes your account and everything saved with it in the cloud: highlights, notes, plans, prayers, memory verses and group posts. A Premium subscription is managed by Apple: cancel it in Settings › Apple Account › Subscriptions.")
                        .foregroundStyle(palette.secondaryText)
                }
            }
        }
        .confirmationDialog("Sign out?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign Out and Keep Data on This Device") { signOut(removeLocalData: false) }
            Button("Sign Out and Remove Data from This Device", role: .destructive) { signOut(removeLocalData: true) }
        } message: {
            Text("Your data stays safe in your account either way.")
        }
        .sheet(isPresented: $showsPasswordChange) { ChangePasswordView() }
        .alert("Delete your account?", isPresented: $confirmDelete) {
            Button("Delete Account", role: .destructive) {
                Task { await deleteAccount() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if user.usesSignInWithApple {
                Text("This permanently deletes your account and your data in the cloud. It can't be undone. You'll confirm with Apple next so Versely also stops using your Apple Account.")
            } else {
                Text("This permanently deletes your account and your data in the cloud. It can't be undone.")
            }
        }
    }

    /// Deletes the account. A Sign in with Apple account first confirms with
    /// Apple so the server can revoke Versely's Apple tokens; cancelling the
    /// Apple sheet leaves everything as it is. Then the attachment files in
    /// the person's iCloud go (the server can't reach them), then the
    /// account and its data on the server (delete-account).
    private func deleteAccount() async {
        let userID = user.id
        guard let appleAccount = await auth.usesSignInWithApple() else { return }
        var appleCode: String?
        if appleAccount {
            switch await AppleReauthorization().authorizationCode() {
            case let .code(code): appleCode = code
            case .cancelled: return
            case let .failed(message):
                auth.errorMessage = message
                return
            }
        }
        await attachments.deleteCloudFiles(userID: userID)
        if await auth.deleteAccount(appleAuthorizationCode: appleCode) {
            sync.accountDidSignOut(removeLocalData: true)
        }
    }

    private var statusText: String {
        switch sync.status {
        case .syncing: String(localized: "Syncing\u{2026}")
        case let .failed(message): message
        case .idle:
            if let last = sync.lastSyncedAt {
                String(localized: "Synced \(last.formatted(.relative(presentation: .named)))", comment: "Sync status, e.g. Synced 5 minutes ago")
            } else {
                String(localized: "Waiting to sync")
            }
        }
    }

    private var statusSymbol: String {
        switch sync.status {
        case .syncing: "arrow.triangle.2.circlepath"
        case .failed: "exclamationmark.icloud"
        case .idle: "checkmark.icloud"
        }
    }

    private var statusColor: Color {
        if case .failed = sync.status { return .orange }
        return palette.text
    }

    private func signOut(removeLocalData: Bool) {
        Task {
            await auth.signOut()
            sync.accountDidSignOut(removeLocalData: removeLocalData)
        }
    }
}

/// A new password for the signed-in account.
private struct ChangePasswordView: View {
    @Environment(AuthService.self) private var auth
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var confirmation = ""

    private var isValid: Bool { password.count >= 6 && password == confirmation }

    var body: some View {
        NavigationStack {
            Form {
                ThemedRows {
                    Section {
                        SecureField(text: $password, prompt: Text("New password (6+ characters)").foregroundStyle(palette.secondaryText)) {
                            Text("New password (6+ characters)")
                        }
                            .textContentType(.newPassword)
                            .accessibilityIdentifier("password.new")
                        SecureField(text: $confirmation, prompt: Text("Confirm new password").foregroundStyle(palette.secondaryText)) {
                            Text("Confirm new password")
                        }
                            .textContentType(.newPassword)
                            .accessibilityIdentifier("password.confirm")
                    } footer: {
                        if !confirmation.isEmpty && password != confirmation {
                            Text("The passwords don't match.").foregroundStyle(palette.secondaryText)
                        } else if let error = auth.errorMessage {
                            Text(error).foregroundStyle(.red)
                        }
                    }
                }
            }
            .themedScreen()
            .onAppear { auth.errorMessage = nil }
            .navigationTitle("Change Password")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(palette.colorScheme, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("Change Password")
                        .font(.headline)
                        .foregroundStyle(palette.text)
                        .accessibilityAddTraits(.isHeader)
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task { if await auth.changePassword(to: password) { dismiss() } }
                    }
                    .disabled(!isValid || auth.isWorking)
                    .accessibilityIdentifier("password.save")
                }
            }
        }
        .themedColorScheme()
    }
}

// MARK: - Sign-in controls

/// Sign In / Create Account, drawn in the theme's colours: the chosen side
/// is a pill in the text colour with the page colour on it, the other side
/// the text colour on the row's surface. (The system segmented control
/// keeps its own greys, which vanish on some theme pages.)
private struct SignInModeSwitch: View {
    @Binding var mode: SignInView.Mode

    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var thumb

    var body: some View {
        HStack(spacing: 4) {
            ForEach(SignInView.Mode.allCases) { item in
                let isSelected = item == mode
                Button {
                    withAnimation(Motion.change(reduceMotion: reduceMotion)) { mode = item }
                } label: {
                    Text(item.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isSelected ? palette.background : palette.text)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(palette.text)
                                    .matchedGeometryEffect(id: "thumb", in: thumb)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier(item == .signIn ? "account.mode.signIn" : "account.mode.createAccount")
            }
        }
        .padding(4)
        .background(palette.surface, in: Capsule())
        .overlay(Capsule().strokeBorder(palette.separator))
    }
}

/// The email form's Sign In / Create Account button: a full-width capsule in
/// the theme's accent with the page colour on it, so it reads as a button
/// on every theme; dimmed (still a button) until the form can be sent.
private struct SignInSubmitButtonStyle: ButtonStyle {
    @Environment(\.palette) private var palette
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body)
            .foregroundStyle(palette.background)
            .frame(minHeight: 50)
            .background(palette.accent, in: Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.45)
            .contentShape(Capsule())
    }
}
