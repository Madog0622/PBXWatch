import SwiftUI

struct AuthView: View {
    @EnvironmentObject var api: APIClient
    @State private var email = ""
    @State private var password = ""
    @State private var mode: Mode = .login
    @State private var isSubmitting = false
    @State private var showError = false

    enum Mode {
        case login
        case register
    }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 24) {
                    VStack(spacing: 12) {
                        LogoMark()
                        Text("PBX Watch")
                            .font(.largeTitle.weight(.bold))
                            .foregroundColor(Theme.textPrimary)
                        Text("Operations console for your PBX.")
                            .foregroundColor(Theme.textSecondary)
                    }

                    Card {
                        Picker("Mode", selection: $mode) {
                            Text("Login").tag(Mode.login)
                            Text("Register").tag(Mode.register)
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: mode) { _ in showError = false }

                        VStack(spacing: 12) {
                            TextField("Email", text: $email)
                                .textInputAutocapitalization(.never)
                                .keyboardType(.emailAddress)
                                .textFieldStyle(.roundedBorder)
                                .onChange(of: email) { _ in showError = false }

                            SecureField("Password", text: $password)
                                .textFieldStyle(.roundedBorder)
                                .onChange(of: password) { _ in showError = false }
                        }

                        Button(mode == .login ? "Sign In" : "Create Account") {
                            Task {
                                isSubmitting = true
                                let success: Bool
                                if mode == .login {
                                    success = await api.login(email: email, password: password)
                                } else {
                                    success = await api.register(email: email, password: password)
                                }
                                isSubmitting = false
                                showError = !success
                            }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(isSubmitting || !isValid)

                        if isSubmitting {
                            ProgressView()
                        }

                        if let err = api.errorMessage, showError {
                            ErrorBanner(message: err)
                        }
                    }

                    Card("Connection") {
                        Text(api.baseURLString)
                            .font(.subheadline)
                        Text("Secure hosted API managed by PBX Watch.")
                            .font(.caption)
                            .foregroundColor(Theme.textSecondary)
                    }
                }
                .padding()
            }
            .foregroundColor(Theme.textPrimary)
        }
    }

    private var isValid: Bool {
        !email.isEmpty && password.count >= 8
    }
}
