import SwiftUI

struct ControlsView: View {
    @EnvironmentObject var api: APIClient
    @AppStorage("notificationsEnabled") private var notificationsEnabled: Bool = true
    @State private var apiBaseDraft: String = ""
    @State private var showSaved = false
    @State private var isReloading = false

    var body: some View {
        NavigationView {
            Form {
                if let err = api.errorMessage {
                    Section {
                        ErrorBanner(message: err)
                    }
                }

                Section("PBX Controls") {
                    Button("Safe Reload") {
                        Task {
                            isReloading = true
                            _ = await api.safeReload()
                            isReloading = false
                        }
                    }
                    .disabled(isReloading || api.activePbxId == nil)
                    if isReloading {
                        ProgressView()
                    }
                    Text("Triggers a safe configuration reload on the active PBX.")
                        .font(.caption)
                        .foregroundColor(Theme.textSecondary)
                }

                Section("Connection") {
                    Text("Current API: \(api.baseURLString)")
                    TextField("https://api.pbxwatch.com", text: $apiBaseDraft)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        .textFieldStyle(.roundedBorder)
                    Button("Save API Base") {
                        api.updateBaseURL(apiBaseDraft)
                        showSaved = true
                        Task { await api.loadPBX() }
                    }
                    if showSaved {
                        Text("Saved.")
                            .font(.caption)
                            .foregroundColor(Theme.textSecondary)
                    }
                }

                Section("Notifications") {
                    Toggle("Alerts", isOn: $notificationsEnabled)
                    Text("Enable local notifications for critical alerts.")
                        .font(.caption)
                        .foregroundColor(Theme.textSecondary)
                }

                Section("Account") {
                    Button("Sign out", role: .destructive) {
                        api.logout()
                    }
                }
            }
            .navigationTitle("Controls")
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .foregroundColor(Theme.textPrimary)
            .onAppear {
                apiBaseDraft = api.baseURLString
                showSaved = false
            }
        }
    }
}
