import SwiftUI

enum AccountForm: Identifiable {
    case register, signIn

    var id: Self { self }
}

struct AccountFormScreen: View {
    let form: AccountForm
    let account: Account
    let sync: Sync
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    @State private var showPassword = false
    @State private var tried = false
    @State private var busy = false
    @State private var failure: String?
    @State private var askReplace = false
    // A sign-in waiting for the answer about another account's records.
    @State private var waiting: PendingSignIn?

    private var register: Bool { form == .register }
    private var title: String { register ? "Hesap aç" : "Giriş yap" }

    private var nameError: String? {
        register && name.trimmed.isEmpty ? "Adını ve soyadını yaz." : nil
    }

    private var emailError: String? {
        email.trimmed.wholeMatch(of: /[^@\s]+@[^@\s]+\.[^@\s]+/) == nil ? "E-posta adresini kontrol et." : nil
    }

    private var passwordError: String? {
        if register && password.count < 8 { return "Şifre en az 8 karakter olmalı." }
        return password.isEmpty ? "Şifreni yaz." : nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if register {
                        Text(accountWhy)
                        TextInput(label: "Adın ve soyadın", text: $name, limit: 100, error: tried ? nameError : nil)
                            .textContentType(.name)
                    }
                    TextInput(label: "E-posta", text: $email, limit: 254, error: tried ? emailError : nil, keyboard: .emailAddress)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    PasswordInput(
                        text: $password, shown: $showPassword, isNew: register,
                        hint: register ? "En az 8 karakter" : nil, error: tried ? passwordError : nil
                    )
                    ErrorText(failure)
                    Button { submit(replaceConfirmed: false) } label: {
                        Text(busy ? "Bekle…" : title)
                            .font(.figtree(.headline, .semibold))
                            .foregroundStyle(Color(.onAccent))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(busy)
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.immediately)
            .background(Color(.background))
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Vazgeç") { dismiss() }
                }
            }
        }
        .alert("Bu telefondaki kayıtlar başka bir hesaba ait", isPresented: $askReplace) {
            Button("Devam et", role: .destructive) {
                if let pending = waiting {
                    waiting = nil
                    Task { await finishOrFail(pending) }
                } else {
                    submit(replaceConfirmed: true)
                }
            }
            Button("Vazgeç", role: .cancel) {
                if let pending = waiting { Task { await account.discard(pending) } }
                waiting = nil
            }
        } message: {
            Text("Devam edersen bu telefondaki ilaçlar ve randevular telefondan kalkar; o hesapta saklı kalırlar. Bu hesabın kayıtları gelir. Çıkış yaptıktan sonra bir değişiklik yaptıysan o kaybolur.")
        }
    }

    private func submit(replaceConfirmed: Bool) {
        tried = true
        guard !busy, nameError == nil, emailError == nil, passwordError == nil else { return }
        busy = true
        failure = nil
        Task {
            defer { busy = false }
            do {
                if register {
                    if !replaceConfirmed, try sync.holdsAnotherAccount(nil) {
                        askReplace = true
                        return
                    }
                    let pending = try await account.register(name: name.trimmed, email: email.trimmed, password: password)
                    try await finish(pending, replace: replaceConfirmed)
                } else {
                    let pending = try await account.signIn(email: email.trimmed, password: password)
                    if try sync.holdsAnotherAccount(pending.userId) {
                        waiting = pending
                        askReplace = true
                    } else {
                        try await finish(pending, replace: false)
                    }
                }
            } catch let error as HTTPError {
                failure = message(for: error.status)
            } catch is URLError {
                failure = "Sunucuya ulaşılamadı. İnternet bağlantını kontrol edip yeniden dene."
            } catch {
                failure = "Bir sorun oldu. Biraz sonra yeniden dene."
            }
        }
    }

    private func finish(_ pending: PendingSignIn, replace: Bool) async throws {
        if replace { try await sync.forgetRecords() }
        account.keep(pending)
        sync.request()
        dismiss()
    }

    private func finishOrFail(_ pending: PendingSignIn) async {
        do {
            try await finish(pending, replace: true)
        } catch {
            failure = "Yapılamadı. Bir daha dene."
        }
    }

    private func message(for status: Int) -> String {
        switch status {
        case 400: "Bilgileri kontrol edip yeniden dene."
        case 401: "E-posta ya da şifre yanlış."
        case 409: "Bu e-postayla açılmış bir hesap var. Giriş yapmayı dene."
        case 429: "Çok fazla deneme oldu. Birkaç dakika sonra yeniden dene."
        default: "Bir sorun oldu. Biraz sonra yeniden dene."
        }
    }
}

private struct PasswordInput: View {
    @Binding var text: String
    @Binding var shown: Bool
    let isNew: Bool
    let hint: String?
    let error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Şifre")
                .font(.figtree(.subheadline, .medium))
                .accessibilityHidden(true)
            HStack {
                Group {
                    if shown {
                        TextField("Şifre", text: $text)
                    } else {
                        SecureField("Şifre", text: $text)
                    }
                }
                .textContentType(isNew ? .newPassword : .password)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                Button(shown ? "Gizle" : "Göster") { shown.toggle() }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 56)
            .background(Color(.card), in: .rect(cornerRadius: 16))
            .overlay {
                if error != nil { RoundedRectangle(cornerRadius: 16).stroke(Color(.error), lineWidth: 2) }
            }
            .onChange(of: text) { _, new in
                if new.count > 128 { text = String(new.prefix(128)) }
            }
            if let error {
                ErrorText(error)
            } else if let hint {
                Hint(hint)
            }
        }
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
