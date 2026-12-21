import SwiftUI

let accountWhy = "Hesap açmak zorunlu değil. Hesap açarsan ilaçların, randevuların ve geçmişin saklanır; telefonunu değiştirsen ya da uygulamayı silip yeniden yüklesen de hepsi geri gelir."

struct AccountSection: View {
    let account: Account
    let sync: Sync
    @State private var form: AccountForm?
    @State private var confirmSignOut = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Hesap")
                .font(.figtree(.callout, .medium))
                .foregroundStyle(Color(.secondaryText))
                .accessibilityAddTraits(.isHeader)
            if case let .signedIn(name, email) = account.state {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.figtree(.headline, .semibold))
                    Text(email).foregroundStyle(Color(.secondaryText))
                }
                Text("Kayıtların bu hesapta saklanıyor.")
                WideButton("Çıkış yap", prominent: false) { confirmSignOut = true }
            } else {
                Text(accountWhy)
                if account.state == .ended {
                    Text("Oturumun kapandı. Kayıtların hesabına gitmeye devam etsin diye yeniden giriş yap.")
                        .foregroundStyle(Color(.error))
                }
                WideButton("Hesap aç", prominent: true) { form = .register }
                WideButton("Giriş yap", prominent: false) { form = .signIn }
            }
        }
        .sheet(item: $form) { AccountFormScreen(form: $0, account: account, sync: sync) }
        .alert("Çıkış yapılsın mı?", isPresented: $confirmSignOut) {
            // Not tied to this view, so leaving the tab doesn't stop the last push.
            Button("Çıkış yap", role: .destructive) { Task { await sync.signOut() } }
            Button("Vazgeç", role: .cancel) {}
        } message: {
            Text("Kayıtların bu telefonda kalır, alarmlar çalmaya devam eder. Yeniden giriş yaptığında buradaki değişiklikler hesabına gider.")
        }
    }
}

struct WideButton: View {
    let title: String
    let prominent: Bool
    let action: () -> Void

    init(_ title: String, prominent: Bool, action: @escaping () -> Void) {
        self.title = title
        self.prominent = prominent
        self.action = action
    }

    var body: some View {
        let label = Text(title)
            .font(.figtree(.headline, .semibold))
            .frame(maxWidth: .infinity, minHeight: 44)
        if prominent {
            Button(action: action) { label.foregroundStyle(Color(.onAccent)) }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        } else {
            Button(action: action) { label }
                .buttonStyle(.bordered)
                .controlSize(.large)
        }
    }
}
