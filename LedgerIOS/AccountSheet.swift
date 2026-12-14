import SwiftUI

struct AccountSheet: View {
    @EnvironmentObject private var store: LedgerStore
    @Environment(\.dismiss) private var dismiss

    private enum EmailMode: Int, Hashable {
        case signIn = 0
        case signUp = 1
    }

    @State private var emailMode: EmailMode = .signIn
    @State private var emailText: String = ""
    @State private var passwordText: String = ""
    @State private var confirmSignOut: Bool = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let session = store.session {
                        signedInContent(session)
                    } else {
                        signedOutContent
                    }
                }
                .padding(18)
            }
            .background(CarbonTheme.surface.ignoresSafeArea())
            .navigationTitle("Аккаунт и облако")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Закрыть") { dismiss() }
                        .foregroundColor(.white)
                }
            }
            .alert("Выйти из аккаунта?", isPresented: $confirmSignOut) {
                Button("Выйти", role: .destructive) {
                    Task { await store.signOut() }
                }
                Button("Отмена", role: .cancel) {}
            } message: {
                Text("Локальная история операций, подписок и целей сохранится на этом iPhone.")
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Signed Out View

    private var signedOutContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Hero Card
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: "icloud.and.arrow.up")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(.white)
                    Spacer()
                    Text("RLS ЗАЩИТА")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(1.1)
                        .foregroundColor(CarbonTheme.canvas)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.white))
                }

                Text("Привязка данных к аккаунту")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.top, 4)

                Text("Привяжи Google, Discord или почту — твои операции, баланс, подписки и цели будут автоматически сохраняться в облаке и восстановятся после переустановки.")
                    .font(.system(size: 12.5))
                    .foregroundColor(.white.opacity(0.72))
                    .lineSpacing(3)
            }
            .padding(18)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(LinearGradient(colors: [Color(hex: 0x24272F), Color(hex: 0x111216)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
            )

            // OAuth Buttons: Google & Discord
            VStack(spacing: 10) {
                Button {
                    Task { await store.signInWithOAuth(provider: .google) }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "g.circle.fill")
                            .font(.system(size: 18, weight: .bold))
                        Text("Продолжить через Google")
                            .font(.system(size: 15, weight: .semibold))
                        Spacer()
                        if store.authBusy {
                            ProgressView().tint(CarbonTheme.canvas)
                        } else {
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 12, weight: .bold))
                        }
                    }
                    .foregroundColor(CarbonTheme.canvas)
                    .padding(.horizontal, 16)
                    .frame(height: 50)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(CarbonTheme.primaryWhite))
                }
                .buttonStyle(ScalePressButtonStyle())
                .disabled(store.authBusy)

                Button {
                    Task { await store.signInWithOAuth(provider: .discord) }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "bubble.left.and.bubble.right.fill")
                            .font(.system(size: 16, weight: .semibold))
                        Text("Продолжить через Discord")
                            .font(.system(size: 15, weight: .semibold))
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 12, weight: .bold))
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .frame(height: 50)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(CarbonTheme.surfaceElevated)
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(CarbonTheme.border, lineWidth: 1))
                    )
                }
                .buttonStyle(ScalePressButtonStyle())
                .disabled(store.authBusy)
            }

            HStack(spacing: 10) {
                Rectangle().fill(CarbonTheme.border).frame(height: 1)
                Text("или по почте")
                    .font(.system(size: 11.5))
                    .foregroundColor(CarbonTheme.muted)
                    .fixedSize()
                Rectangle().fill(CarbonTheme.border).frame(height: 1)
            }
            .padding(.vertical, 4)

            MotionGlassSegmentedControl(
                options: [("Вход", EmailMode.signIn), ("Регистрация", EmailMode.signUp)],
                selection: $emailMode
            )

            VStack(spacing: 10) {
                TextField("Почта (например, name@gmail.com)", text: $emailText)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .foregroundColor(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 48)
                    .background(
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .fill(CarbonTheme.surfaceElevated)
                            .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(CarbonTheme.border, lineWidth: 1))
                    )

                SecureField("Пароль (минимум 6 символов)", text: $passwordText)
                    .foregroundColor(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 48)
                    .background(
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .fill(CarbonTheme.surfaceElevated)
                            .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(CarbonTheme.border, lineWidth: 1))
                    )
            }

            if let err = store.authError {
                Text(err)
                    .font(.system(size: 12.5))
                    .foregroundColor(Color(hex: 0xE5A3A3))
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.white.opacity(0.05))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color(hex: 0xE5A3A3).opacity(0.35), lineWidth: 1))
                    )
            }

            if let notice = store.authNotice {
                Text(notice)
                    .font(.system(size: 12.5))
                    .foregroundColor(.white)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.white.opacity(0.08))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(CarbonTheme.border, lineWidth: 1))
                    )
            }

            Button {
                Task {
                    if emailMode == .signIn {
                        await store.signInWithEmail(email: emailText, password: passwordText)
                    } else {
                        await store.signUpWithEmail(email: emailText, password: passwordText)
                    }
                }
            } label: {
                HStack {
                    if store.authBusy {
                        ProgressView().tint(CarbonTheme.canvas)
                    }
                    Text(emailMode == .signIn ? "Войти и синхронизировать" : "Создать аккаунт")
                        .font(.system(size: 15, weight: .bold))
                }
                .foregroundColor(CarbonTheme.canvas)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(CarbonTheme.primaryWhite))
            }
            .buttonStyle(ScalePressButtonStyle())
            .disabled(store.authBusy)
        }
    }

    // MARK: - Signed In View

    private func signedInContent(_ session: SupabaseSession) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Text(session.user.avatarInitial)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(CarbonTheme.canvas)
                        .frame(width: 48, height: 48)
                        .background(Circle().fill(CarbonTheme.primaryWhite))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(session.user.bestLabel)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                        if let email = session.user.email, email != session.user.bestLabel {
                            Text(email)
                                .font(.system(size: 12))
                                .foregroundColor(CarbonTheme.muted)
                                .lineLimit(1)
                        }
                        Text("Провайдер: \((session.user.provider ?? "email").capitalized)")
                            .font(.system(size: 11.5))
                            .foregroundColor(CarbonTheme.silver)
                    }
                    Spacer()
                }

                Rectangle().fill(Color.white.opacity(0.10)).frame(height: 1)

                HStack {
                    Text(syncLabel)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(syncColor)
                    Spacer()
                    if case .syncing = store.syncState {
                        ProgressView().tint(.white)
                    }
                }
            }
            .padding(18)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(LinearGradient(colors: [Color(hex: 0x24272F), Color(hex: 0x111216)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
            )

            // Stats Summary
            HStack(spacing: 10) {
                statBox(title: "Операций", value: "\(store.transactions.count)")
                statBox(title: "Подписок", value: "\(store.subscriptions.count)")
                statBox(title: "Целей", value: "\(store.goals.count)")
            }

            Button {
                Task { await store.syncWithCloud(manual: true, mergeOnConflict: false) }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                    Text("Синхронизировать сейчас")
                }
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(CarbonTheme.canvas)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(CarbonTheme.primaryWhite))
            }
            .buttonStyle(ScalePressButtonStyle())

            Button {
                confirmSignOut = true
            } label: {
                Text("Выйти из аккаунта")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Color(hex: 0xE5A3A3))
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(CarbonTheme.surfaceElevated)
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(CarbonTheme.border, lineWidth: 1))
                    )
            }
            .buttonStyle(ScalePressButtonStyle())
        }
    }

    private func statBox(title: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 18, weight: .bold))
                .monospacedDigit()
                .foregroundColor(.white)
            Text(title)
                .font(.system(size: 11))
                .foregroundColor(CarbonTheme.muted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(CarbonTheme.surfaceElevated)
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(CarbonTheme.border, lineWidth: 1))
        )
    }

    private var syncLabel: String {
        switch store.syncState {
        case .localOnly:
            return "Только локально"
        case .syncing:
            return "Синхронизация с облаком..."
        case .synced(let date):
            let df = DateFormatter()
            df.locale = Locale(identifier: "ru_RU")
            df.dateFormat = "HH:mm:ss"
            return "Синхронизировано в \(df.string(from: date))"
        case .error(let msg):
            return "Ошибка: \(msg)"
        }
    }

    private var syncColor: Color {
        switch store.syncState {
        case .error: return Color(hex: 0xE5A3A3)
        case .synced: return .white
        default: return CarbonTheme.silver
        }
    }
}
