import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var api: APIClient
    @AppStorage("notificationsEnabled") private var notificationsEnabled: Bool = true
    @State private var apiBaseDraft: String = ""
    @State private var showSaved = false

    var body: some View {
        NavigationView {
            Form {
                Section("Connection") {
                    Text("Current API: \(api.baseURLString)")
                    Text("Secure hosted API managed by PBX Watch.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Section("API Base URL") {
                    TextField("https://api.pbxwatch.com", text: $apiBaseDraft)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        .textFieldStyle(.roundedBorder)
                    Button("Save API Base") {
                        api.updateBaseURL(apiBaseDraft)
                        showSaved = true
                        Task {
                            await api.loadPBX()
                        }
                    }
                    if showSaved {
                        Text("Saved.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                Section("Notifications") {
                    Toggle("Alerts", isOn: $notificationsEnabled)
                    Text("Enable local notifications for critical alerts.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Section("Account") {
                    Button("Sign out", role: .destructive) {
                        api.logout()
                    }
                }

                Section("About") {
                    Text("PBX Watch")
                    Text("Monitoring companion for PBX systems")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("Settings")
            .onAppear {
                apiBaseDraft = api.baseURLString
                showSaved = false
            }
        }
    }
}
