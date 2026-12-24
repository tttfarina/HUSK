import SwiftUI
import ConversationCore

/// The account: creating one, signing in, a forgotten password, and once signed in, leaving or deleting it.
/// The first screen of the app, then a page of the personal space.
struct AccountView: View {
    @Bindable var account: AccountModel
    /// The first screen of the app: the account, or going on without one.
    var isEntry = false

    private enum Field: Hashable { case email, password, code }

    @State private var confirmsSignOut = false
    @State private var confirmsDelete = false
    @State private var deletePassword = ""
    @State private var isDeleted = false
    @FocusState private var field: Field?

    /// Signed in, with nothing left to finish.
    private var signedIn: AccountStatus? {
        guard let status = account.status, !status.needsSignIn, account.step == .form else { return nil }
        return status
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DSSpace.xl) {
                if let signedIn { home(signedIn) } else { form }
            }
            .padding(DSSpace.l)
            .padding(.top, isEntry ? DSSpace.xxl : 0)
            .frame(maxWidth: 480, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(DSColor.background.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .task { await account.load() }
        .onChange(of: account.step) { _, step in
            switch step {
            case .form: field = nil
            case .code: field = .code
            case .password: field = .password
            }
        }
        .onDisappear {
            // A code that was sent can still be typed later; the rest is not kept.
            if account.step == .form, !account.isWorking { account.reset() }
        }
    }

    // MARK: Without an account

    @ViewBuilder
    private var form: some View {
        heading(title, hint: hint)
        VStack(spacing: DSSpace.m) {
            switch account.step {
            case .form:
                emailField
                if account.mode != .forgotten { passwordField }
            case .code:
                box {
                    TextField(text: $account.code) { Text("account.code") }
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                        .focused($field, equals: .code)
                }
            case .password:
                passwordField
            }
        }
        problemLine
        VStack(spacing: DSSpace.s) {
            SoftButton(title: action) { submit() }
                .disabled(!account.canSubmit)
            links
            // Never blocked, even while waiting for the network: nobody is locked out of their day.
            if isEntry {
                Button { account.enterWithoutAccount() } label: {
                    Text("account.without")
                        .font(DSFont.footnote)
                        .foregroundStyle(DSColor.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: DSMetrics.minTap)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var title: LocalizedStringKey {
        switch account.step {
        case .code: return "account.code.title"
        case .password: return "account.password.title"
        case .form:
            switch account.mode {
            case .create: return "account.create.title"
            case .signIn: return "account.signIn.title"
            case .forgotten: return "account.forgotten.title"
            }
        }
    }

    private var hint: Text? {
        switch account.step {
        case .code:
            return account.mode == .forgotten
                ? Text("account.code.hint.forgotten \(account.email)") : Text("account.code.hint \(account.email)")
        case .password: return Text("account.password.hint")
        case .form:
            switch account.mode {
            case .create: return Text("account.create.hint")
            case .signIn: return Text("account.signIn.hint")
            case .forgotten: return Text("account.forgotten.hint")
            }
        }
    }

    private var action: LocalizedStringKey {
        switch account.step {
        case .code: return "account.code.action"
        case .password: return "account.password.action"
        case .form:
            switch account.mode {
            case .create: return "account.create.action"
            case .signIn: return "account.signIn.action"
            case .forgotten: return "account.forgotten.action"
            }
        }
    }

    @ViewBuilder
    private var links: some View {
        switch account.step {
        case .code:
            link("account.code.again") { Task { await account.sendCodeAgain() } }
            link("account.code.otherEmail") { account.choose(account.mode) }
        case .password:
            EmptyView()
        case .form:
            switch account.mode {
            case .create:
                link("account.haveOne") { account.choose(.signIn) }
            case .signIn:
                link("account.forgot") { account.choose(.forgotten) }
                if account.status == nil { link("account.new") { account.choose(.create) } }
            case .forgotten:
                link("account.backToSignIn") { account.choose(.signIn) }
            }
        }
    }

    private var emailField: some View {
        box {
            TextField(text: $account.email) { Text("account.email") }
                .keyboardType(.emailAddress)
                .textContentType(.username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($field, equals: .email)
                .submitLabel(account.mode == .forgotten ? .send : .next)
                .onSubmit { if account.mode == .forgotten { submit() } else { field = .password } }
        }
    }

    private var passwordField: some View {
        box {
            SecureField("account.password", text: $account.password)
                .textContentType(account.mode == .signIn ? .password : .newPassword)
                .focused($field, equals: .password)
                .submitLabel(.go)
                .onSubmit { submit() }
        }
    }

    private func submit() {
        guard account.canSubmit else { return }
        isDeleted = false
        Task { await account.submit() }
    }

    // MARK: Signed in

    @ViewBuilder
    private func home(_ status: AccountStatus) -> some View {
        heading("account.title", hint: Text(verbatim: status.email))
        Text("account.home.hint")
            .font(DSFont.callout)
            .foregroundStyle(DSColor.textSecondary)
        problemLine
        VStack(spacing: DSSpace.s) {
            SoftButton(title: "account.signOut", kind: .secondary) { confirmsSignOut = true }
                .confirmationDialog(
                    Text("account.signOut.title"), isPresented: $confirmsSignOut, titleVisibility: .visible
                ) {
                    Button("account.signOut") { Task { await account.signOut() } }
                    Button("task.form.cancel", role: .cancel) {}
                } message: {
                    Text("account.signOut.message")
                }
            link("account.delete") { confirmsDelete = true }
                .alert(Text("account.delete.title"), isPresented: $confirmsDelete) {
                    SecureField("account.password", text: $deletePassword)
                        .textContentType(.password)
                    Button("account.delete.confirm", role: .destructive) { delete() }
                    Button("task.form.cancel", role: .cancel) { deletePassword = "" }
                } message: {
                    Text("account.delete.message")
                }
        }
        .disabled(account.isWorking)
    }

    private func delete() {
        let typed = deletePassword
        deletePassword = ""
        Task { isDeleted = await account.delete(password: typed) }
    }

    // MARK: Pieces

    private func heading(_ title: LocalizedStringKey, hint: Text?) -> some View {
        VStack(alignment: .leading, spacing: DSSpace.s) {
            Text(title)
                .font(DSFont.largeTitle)
                .foregroundStyle(DSColor.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if let hint {
                hint
                    .font(DSFont.body)
                    .foregroundStyle(DSColor.textSecondary)
            }
        }
    }

    private func box<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .font(DSFont.body)
            .padding(.horizontal, DSSpace.l)
            .frame(minHeight: DSMetrics.minTap + DSSpace.s)
            .dsPaper(radius: DSRadius.m)
            .disabled(account.isWorking)
    }

    private func link(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(DSFont.callout)
                .foregroundStyle(DSColor.textSecondary)
                .frame(maxWidth: .infinity, minHeight: DSMetrics.minTap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(account.isWorking)
    }

    /// What did not work, in the colour of the text: it is an information, not a fault.
    @ViewBuilder
    private var problemLine: some View {
        if account.isWorking {
            ProgressView().frame(maxWidth: .infinity)
        } else if let problem = account.problem {
            Label(L10n.key("account.problem.\(problem.rawValue)"), systemImage: "info.circle")
                .font(DSFont.callout)
                .foregroundStyle(DSColor.textPrimary)
        } else if isDeleted {
            Label("account.delete.done", systemImage: "checkmark")
                .font(DSFont.callout)
                .foregroundStyle(DSColor.textPrimary)
        }
    }
}
