import SwiftUI

/// Local-only Password Vault & 2FA / TOTP Authenticator UI.
struct LocalVaultView: View {
    enum Tab: String, CaseIterable {
        case totp = "2FA Codes"
        case passwords = "Passwords"
        case settings = "Security"
    }

    @ObservedObject private var service = LocalVaultService.shared
    @State private var selectedTab: Tab = .totp
    @State private var passphrase = ""
    @State private var confirmPassphrase = ""
    @State private var enableTouchIDOnCreate = true
    @State private var search = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                SheetHeader(
                    title: "Password Vault & 2FA",
                    detail: "AES-256-GCM encrypted on this Mac. Zero cloud, auto-clearing clipboard."
                )
                Spacer()
                if service.isUnlocked {
                    Button {
                        service.lock()
                        passphrase = ""
                    } label: {
                        Label("Lock", systemImage: "lock.fill")
                    }
                    .controlSize(.small)
                }
            }

            if !service.hasVault {
                setupView
            } else if !service.isUnlocked {
                unlockView
            } else {
                unlockedView
            }

            if let error = service.errorMessage {
                Text(verbatim: error)
                    .font(.caption)
                    .foregroundStyle(.red)
            } else if let status = service.statusMessage {
                HStack(spacing: 6) {
                    Text(verbatim: status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if service.clipboardClearRemaining > 0 {
                        Text("(\(service.clipboardClearRemaining)s)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.orange)
                    }
                }
            }
        }
        .padding(18)
        .frame(width: 540, height: 520)
        .onChange(of: service.lockGeneration) { _, _ in
            passphrase = ""
            confirmPassphrase = ""
            search = ""
        }
    }

    // MARK: - Setup View

    private var setupView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Create Your Local Vault")
                .font(.headline)
            Text("Choose a master passphrase (at least 8 characters). Navaja never sends your secrets anywhere, so there is no cloud recovery if you forget it.")
                .font(.caption)
                .foregroundStyle(.secondary)

            SecureField("Master passphrase", text: $passphrase)
                .textFieldStyle(.roundedBorder)
            SecureField("Confirm master passphrase", text: $confirmPassphrase)
                .textFieldStyle(.roundedBorder)

            if service.canUseBiometrics {
                Toggle("Allow Touch ID / Mac password unlock", isOn: $enableTouchIDOnCreate)
            }

            HStack {
                if service.isBusy {
                    ProgressView().controlSize(.small)
                }
                Spacer()
                Button(service.isBusy ? "Encrypting…" : "Create Encrypted Vault") {
                    guard passphrase == confirmPassphrase else {
                        service.errorMessage = String(localized: "Passphrases do not match.")
                        return
                    }
                    service.createVault(passphrase: passphrase, enableTouchID: enableTouchIDOnCreate && service.canUseBiometrics)
                    passphrase = ""
                    confirmPassphrase = ""
                }
                .buttonStyle(.borderedProminent)
                .disabled(service.isBusy || passphrase.count < 8 || confirmPassphrase.isEmpty)
            }
            Spacer()
        }
        .padding(.top, 8)
    }

    // MARK: - Unlock View

    private var unlockView: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "lock.shield.fill")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                Text("Vault Locked")
                    .font(.headline)
            }

            SecureField("Master passphrase", text: $passphrase)
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    service.unlock(passphrase: passphrase)
                    passphrase = ""
                }

            HStack(spacing: 10) {
                Button(service.isBusy ? "Unlocking…" : "Unlock") {
                    service.unlock(passphrase: passphrase)
                    passphrase = ""
                }
                .buttonStyle(.borderedProminent)
                .disabled(service.isBusy || passphrase.isEmpty)

                if service.isBusy {
                    ProgressView().controlSize(.small)
                }

                if service.touchIDEnabled && service.canUseBiometrics {
                    Button {
                        Task { await service.unlockWithTouchID() }
                    } label: {
                        Label("Unlock with Touch ID", systemImage: "touchid")
                    }
                }
                Spacer()
            }
            Spacer()
        }
        .padding(.top, 8)
    }

    // MARK: - Unlocked View

    private var unlockedView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("", selection: $selectedTab) {
                ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            switch selectedTab {
            case .totp:
                VaultTOTPTab(service: service, search: $search)
            case .passwords:
                VaultPasswordsTab(service: service, search: $search)
            case .settings:
                VaultSecurityTab(service: service)
            }
        }
    }
}

// MARK: - 2FA / TOTP Tab

private struct VaultTOTPTab: View {
    @ObservedObject var service: LocalVaultService
    @Binding var search: String
    @State private var showingAdd = false
    @State private var deleting: TOTPAccount?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("Filter 2FA accounts…", text: $search)
                    .textFieldStyle(.roundedBorder)
                Button {
                    showingAdd = true
                } label: {
                    Label("Add 2FA", systemImage: "plus")
                }
            }

            TimelineView(.periodic(from: .now, by: 1)) { context in
                let now = context.date
                if filtered.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "key.viewfinder")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                        Text("No 2FA accounts yet")
                            .foregroundStyle(.secondary)
                        Text("Paste an otpauth:// URI or enter a Base32 setup key.")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(filtered) { account in
                                totpRow(account: account, now: now)
                            }
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showingAdd) {
            AddTOTPSheet(service: service)
        }
        .confirmationDialog(
            "Delete this 2FA account?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { account in
            Button("Delete", role: .destructive) { service.deleteTOTP(account.id) }
        } message: {
            Text("Make sure you have backup codes for \($0.displayTitle). This cannot be undone.")
        }
    }

    private var filtered: [TOTPAccount] {
        guard !search.isEmpty else { return service.totpAccounts }
        return service.totpAccounts.filter {
            $0.issuer.localizedStandardContains(search) || $0.account.localizedStandardContains(search)
        }
    }

    private func totpRow(account: TOTPAccount, now: Date) -> some View {
        let rawCode = (try? TOTPGenerator.code(for: account, at: now)) ?? "------"
        let remaining = TOTPGenerator.remainingSeconds(date: now, period: account.period)
        let progress = TOTPGenerator.progress(date: now, period: account.period)

        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: account.issuer.isEmpty ? account.account : account.issuer)
                    .font(.headline)
                    .lineLimit(1)
                if !account.issuer.isEmpty && !account.account.isEmpty {
                    Text(verbatim: account.account)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(verbatim: TOTPGenerator.formatted(rawCode))
                    .font(.system(.title3, design: .monospaced).weight(.semibold))
                    .foregroundStyle(remaining <= 5 ? .orange : .primary)
                HStack(spacing: 6) {
                    ProgressView(value: progress)
                        .frame(width: 54)
                        .tint(remaining <= 5 ? .orange : .accentColor)
                    Text("\(remaining)s")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 24, alignment: .trailing)
                }
            }
            Button {
                service.copySecret(rawCode, label: "\(account.displayTitle) code")
            } label: {
                Image(systemName: "doc.on.doc")
            }
            .buttonStyle(.bordered)
            .help("Copy code (clears clipboard in 30s)").accessibilityLabel("Copy code (clears clipboard in 30s)")

            Button {
                deleting = account
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .accessibilityLabel("Delete 2FA account")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

private struct AddTOTPSheet: View {
    @ObservedObject var service: LocalVaultService
    @Environment(\.dismiss) private var dismiss

    @State private var mode = 0 // 0 = URI, 1 = Manual
    @State private var uri = ""
    @State private var issuer = ""
    @State private var account = ""
    @State private var secret = ""
    @State private var digits = 6
    @State private var period = 30
    @State private var algorithm: TOTPAlgorithm = .sha1

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add 2FA Account")
                .font(.headline)
            Picker("", selection: $mode) {
                Text("otpauth:// URI").tag(0)
                Text("Manual Key").tag(1)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if mode == 0 {
                Text("Paste the otpauth://totp/... link from your account's 2FA setup.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("otpauth://totp/Issuer:you@example.com?secret=...", text: $uri)
                    .textFieldStyle(.roundedBorder)
            } else {
                TextField("Issuer (e.g. GitHub)", text: $issuer).textFieldStyle(.roundedBorder)
                TextField("Account (e.g. you@example.com)", text: $account).textFieldStyle(.roundedBorder)
                TextField("Base32 Secret Key", text: $secret).textFieldStyle(.roundedBorder)
                HStack {
                    Picker("Digits", selection: $digits) {
                        Text("6").tag(6)
                        Text("8").tag(8)
                    }
                    Picker("Period", selection: $period) {
                        Text("30s").tag(30)
                        Text("60s").tag(60)
                    }
                    Picker("Hash", selection: $algorithm) {
                        ForEach(TOTPAlgorithm.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                }
            }

            if let error = service.errorMessage {
                Text(verbatim: error).font(.caption).foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Save") {
                    let ok: Bool
                    if mode == 0 {
                        ok = service.addTOTPFromURI(uri)
                    } else {
                        ok = service.addTOTPManual(
                            issuer: issuer,
                            account: account,
                            secretBase32: secret,
                            digits: digits,
                            period: period,
                            algorithm: algorithm
                        )
                    }
                    if ok { dismiss() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(mode == 0 ? uri.isEmpty : secret.isEmpty)
            }
        }
        .padding(18)
        .frame(width: 420)
        .onChange(of: service.isUnlocked) { _, unlocked in
            if !unlocked { dismiss() }
        }
    }
}

// MARK: - Passwords Tab

private struct VaultPasswordsTab: View {
    @ObservedObject var service: LocalVaultService
    @Binding var search: String
    @State private var editing: VaultLogin?
    @State private var showingNew = false
    @State private var revealedIDs: Set<UUID> = []
    @State private var deleting: VaultLogin?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("Search passwords…", text: $search)
                    .textFieldStyle(.roundedBorder)
                Button {
                    showingNew = true
                } label: {
                    Label("Add Login", systemImage: "plus")
                }
            }

            if filtered.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "lock.rectangle.stack")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Text("No saved logins yet")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(filtered) { login in
                            loginRow(login)
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showingNew) {
            EditLoginSheet(login: nil, onActivity: { service.noteUserActivity() }, onSave: { service.saveLogin($0) })
        }
        .sheet(item: $editing) { item in
            EditLoginSheet(login: item, onActivity: { service.noteUserActivity() }, onSave: { service.saveLogin($0) })
        }
        .confirmationDialog(
            "Delete this login?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { login in
            Button("Delete", role: .destructive) { service.deleteLogin(login.id) }
        } message: {
            Text(verbatim: $0.title)
        }
    }

    private var filtered: [VaultLogin] {
        guard !search.isEmpty else { return service.logins }
        return service.logins.filter {
            $0.title.localizedStandardContains(search)
                || $0.username.localizedStandardContains(search)
                || $0.url.localizedStandardContains(search)
        }
    }

    private func loginRow(_ login: VaultLogin) -> some View {
        let isRevealed = revealedIDs.contains(login.id)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: login.title.isEmpty ? "Untitled" : login.title)
                        .font(.headline)
                        .lineLimit(1)
                    if !login.username.isEmpty {
                        Text(verbatim: login.username)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                if !login.username.isEmpty {
                    Button("User") {
                        service.copySecret(login.username, label: "Username")
                    }
                    .controlSize(.small)
                }
                Button("Password") {
                    service.copySecret(login.password, label: "Password")
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)

                Button {
                    if isRevealed { revealedIDs.remove(login.id) } else { revealedIDs.insert(login.id) }
                    service.noteUserActivity()
                } label: {
                    Image(systemName: isRevealed ? "eye.slash" : "eye")
                }
                .buttonStyle(.borderless)
                .help(isRevealed ? "Hide password" : "Reveal password").accessibilityLabel(isRevealed ? "Hide password" : "Reveal password")

                Button {
                    editing = login
                } label: {
                    Image(systemName: "pencil")
                }
                .buttonStyle(.borderless)
                .help("Edit").accessibilityLabel("Edit")

                Button {
                    deleting = login
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Delete").accessibilityLabel("Delete")
            }
            if isRevealed {
                Text(verbatim: login.password)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

private struct EditLoginSheet: View {
    let login: VaultLogin?
    let onActivity: () -> Void
    let onSave: (VaultLogin) -> Bool
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var username = ""
    @State private var password = ""
    @State private var url = ""
    @State private var notes = ""
    @State private var genOptions = PasswordGenerator.Options()
    @State private var saveError: String?
    @ObservedObject private var service = LocalVaultService.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(login == nil ? "Add Login" : "Edit Login")
                .font(.headline)

            TextField("Title (e.g. GitHub)", text: $title).textFieldStyle(.roundedBorder)
            TextField("Username or Email", text: $username).textFieldStyle(.roundedBorder)
            HStack {
                TextField("Password", text: $password)
                    .font(.system(.body, design: .monospaced))
                    .textFieldStyle(.roundedBorder)
                Button("Generate") {
                    if let generated = try? PasswordGenerator.generate(genOptions) {
                        password = generated
                    }
                }
            }
            HStack(spacing: 10) {
                Stepper("Len \(genOptions.length)", value: $genOptions.length, in: 12...48)
                    .fixedSize()
                Toggle("A–Z", isOn: $genOptions.uppercase).toggleStyle(.checkbox)
                Toggle("0–9", isOn: $genOptions.digits).toggleStyle(.checkbox)
                Toggle("!@#", isOn: $genOptions.symbols).toggleStyle(.checkbox)
            }
            .font(.caption)

            TextField("Website URL (optional)", text: $url).textFieldStyle(.roundedBorder)
            TextField("Notes (optional)", text: $notes).textFieldStyle(.roundedBorder)

            if let saveError {
                Text(verbatim: saveError).font(.caption).foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Save") {
                    var item = login ?? VaultLogin(title: title, username: username, password: password)
                    item.title = title.trimmingCharacters(in: .whitespaces)
                    item.username = username.trimmingCharacters(in: .whitespaces)
                    item.password = password
                    item.url = url.trimmingCharacters(in: .whitespaces)
                    item.notes = notes
                    if onSave(item) {
                        dismiss()
                    } else {
                        saveError = service.errorMessage
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || password.isEmpty)
            }
        }
        .padding(18)
        .frame(width: 440)
        .onChange(of: service.isUnlocked) { _, unlocked in
            if !unlocked { dismiss() }
        }
        .onChange(of: title) { _, _ in onActivity() }
        .onChange(of: username) { _, _ in onActivity() }
        .onChange(of: password) { _, _ in onActivity() }
        .onChange(of: notes) { _, _ in onActivity() }
        .onAppear {
            if let login {
                title = login.title
                username = login.username
                password = login.password
                url = login.url
                notes = login.notes
            } else if let generated = try? PasswordGenerator.generate(genOptions) {
                password = generated
            }
        }
    }
}

// MARK: - Security Settings Tab

private struct VaultSecurityTab: View {
    @ObservedObject var service: LocalVaultService
    @State private var newPassphrase = ""
    @State private var confirmPassphrase = ""

    var body: some View {
        Form {
            Section("Locking") {
                Picker("Auto-lock after inactivity", selection: $service.autoLockTimeout) {
                    ForEach(VaultAutoLockTimeout.allCases, id: \.self) {
                        Text($0.label).tag($0)
                    }
                }
                if service.canUseBiometrics {
                    Toggle(
                        "Unlock with Touch ID / Mac password",
                        isOn: Binding(
                            get: { service.touchIDEnabled },
                            set: { service.setTouchIDEnabled($0) }
                        )
                    )
                }
            }

            Section("Change Master Passphrase") {
                SecureField("New master passphrase (min 8 chars)", text: $newPassphrase)
                SecureField("Confirm new passphrase", text: $confirmPassphrase)
                Button("Update Master Passphrase") {
                    guard newPassphrase == confirmPassphrase else {
                        service.errorMessage = String(localized: "Passphrases do not match.")
                        return
                    }
                    service.changeMasterPassphrase(newPassphrase: newPassphrase)
                    newPassphrase = ""
                    confirmPassphrase = ""
                }
                .disabled(newPassphrase.count < 8 || confirmPassphrase.isEmpty)
            }

            Section("Storage") {
                Text("Encrypted with AES-256 and saved only on this Mac.")
                Text("PBKDF2-HMAC-SHA256, \(Int(service.activeRounds).formatted()) rounds. File: ~/Library/Application Support/Navaja/vault.enc")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
