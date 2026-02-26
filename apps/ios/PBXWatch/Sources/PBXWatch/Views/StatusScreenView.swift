import SwiftUI
import UIKit

struct StatusScreenView: View {
    @EnvironmentObject var api: APIClient
    @State private var showAdd = false
    @State private var onboardingStep: Int = 1
    @State private var pairingCode: String? = nil
    @State private var pairingExpiresAt: String? = nil
    @State private var isPairingLoading = false
    @State private var isFinishing = false

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 16) {
                    if let err = api.errorMessage {
                        ErrorBanner(message: err)
                    }

                    PBXListView(showAdd: $showAdd)

                    if shouldShowOnboarding {
                        onboardingCard
                    }

                    Card("Last Refresh") {
                        if let refreshed = api.lastStatusRefresh {
                            Text(refreshed.formatted(date: .abbreviated, time: .shortened))
                                .font(.subheadline)
                        } else {
                            Text("No refresh yet")
                                .font(.subheadline)
                                .foregroundColor(Theme.textSecondary)
                        }
                        Text("Status auto-refreshes every 15 seconds.")
                            .font(.caption)
                            .foregroundColor(Theme.textSecondary)
                    }

                    StatusCardView()

                    Card("Status Details") {
                        if let status = api.status {
                            if let statusJson = status.statusJson {
                                Text(statusJson.prettyPrinted())
                                    .font(.system(.footnote, design: .monospaced))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                Text("No status details reported yet.")
                                    .foregroundColor(Theme.textSecondary)
                            }
                        } else {
                            EmptyState(title: "No status", subtitle: "Select a PBX to load details.")
                        }
                    }
                }
                .padding()
            }
            .background(Theme.background)
            .foregroundColor(Theme.textPrimary)
            .navigationTitle("Status")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Refresh") { Task { await api.loadStatus() } }
                }
            }
            .onAppear { Task { await api.loadStatus() } }
            .onReceive(Timer.publish(every: 15, on: .main, in: .common).autoconnect()) { _ in
                Task { await api.loadStatus() }
            }
            .refreshable {
                await api.loadStatus()
            }
            .sheet(isPresented: $showAdd) {
                PBXFormView(mode: .add)
            }
            .onChange(of: api.activePbxId) { _ in
                onboardingStep = 1
                pairingCode = nil
            }
        }
    }

    private var shouldShowOnboarding: Bool {
        guard api.activePbxId != nil else { return true }
        return api.status?.connected != true
    }

    private var installCommand: String {
        return "curl -sSL https://api.pbxwatch.com/agent/install | sudo bash"
    }

    private var onboardingCard: some View {
        Card("Agent Setup Required") {
            Group {
                if api.activePbxId == nil {
                    Text("Add a PBX to start agent installation.")
                        .foregroundColor(Theme.textSecondary)
                    Button("Add PBX") { showAdd = true }
                        .buttonStyle(PrimaryButtonStyle())
                } else {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(spacing: 10) {
                            Image(systemName: "bolt.horizontal.circle.fill")
                                .font(.title3)
                                .foregroundColor(Theme.accent)
                            Text("Agent Setup Required")
                                .font(.headline)
                        }
                        Text("Follow these steps to install and pair the PBX agent.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)

                        HStack(spacing: 8) {
                            ForEach(1...3, id: \.self) { step in
                                Circle()
                                    .fill(step <= onboardingStep ? Theme.accent : Color(.systemGray4))
                                    .frame(width: 10, height: 10)
                            }
                            Spacer()
                            Text("Step \(onboardingStep) of 3")
                                .font(.caption)
                                .foregroundColor(Theme.textSecondary)
                        }

                        if onboardingStep == 1 {
                            Text("Step 1: Install Agent")
                                .font(.headline)
                            Text("Run the command below on your PBX server.")
                                .font(.subheadline)
                                .foregroundColor(Theme.textSecondary)
                            Text(installCommand)
                                .font(.system(.footnote, design: .monospaced))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10)
                                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.surfaceAlt))
                            Button("Copy Install Command") {
                                UIPasteboard.general.string = installCommand
                            }
                            .buttonStyle(SecondaryButtonStyle())
                        } else if onboardingStep == 2 {
                            Text("Step 2: Pair Agent")
                                .font(.headline)
                            Text("Paste the pairing code into the installer prompt.")
                                .font(.subheadline)
                                .foregroundColor(Theme.textSecondary)
                            if isPairingLoading {
                                ProgressView()
                            } else if let pairingCode {
                                Text(pairingCode)
                                    .font(.title3)
                                    .bold()
                                if let pairingExpiresAt {
                                    Text("Expires at \(pairingExpiresAt)")
                                        .font(.caption)
                                        .foregroundColor(Theme.textSecondary)
                                }
                                Button("Copy Pairing Code") {
                                    UIPasteboard.general.string = pairingCode
                                }
                                .buttonStyle(SecondaryButtonStyle())
                            } else {
                                Button("Generate Pairing Code") {
                                    Task { await startPairing() }
                                }
                                .buttonStyle(SecondaryButtonStyle())
                            }
                        } else {
                            Text("Step 3: Verify Connection")
                                .font(.headline)
                            Text("We will keep checking until the agent connects.")
                                .font(.subheadline)
                                .foregroundColor(Theme.textSecondary)
                            Button("Check Status") {
                                Task { await api.loadStatus() }
                            }
                            .buttonStyle(SecondaryButtonStyle())
                            if api.status?.connected == true {
                                Text("Connected — setup complete.")
                                    .font(.caption)
                                    .foregroundColor(Theme.textSecondary)
                            }
                        }

                        HStack(spacing: 12) {
                            Button("Back") {
                                onboardingStep = max(1, onboardingStep - 1)
                            }
                            .buttonStyle(SecondaryButtonStyle())
                            .disabled(onboardingStep == 1)

                            Button(onboardingStep == 3 ? "Finish" : "Next") {
                                if onboardingStep < 3 {
                                    onboardingStep += 1
                                } else {
                                    isFinishing = true
                                    Task {
                                        await api.loadStatus()
                                        isFinishing = false
                                    }
                                }
                            }
                            .buttonStyle(PrimaryButtonStyle())
                            .disabled(
                                (onboardingStep == 2 && pairingCode == nil && !isPairingLoading) ||
                                (onboardingStep == 3 && api.status?.connected != true)
                            )
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .onAppear {
                        Task { await startPairing() }
                    }
                }
            }
        }
    }

    private func startPairing() async {
        guard let pbxId = api.activePbxId, pairingCode == nil, !isPairingLoading else { return }
        isPairingLoading = true
        if let res = await api.startPairing(pbxId: pbxId) {
            pairingCode = res.pairingCode
            pairingExpiresAt = res.expiresAt
        }
        isPairingLoading = false
    }
}
