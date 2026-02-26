import SwiftUI
import UIKit

struct PBXPairingView: View {
    @EnvironmentObject var api: APIClient
    @Environment(\.dismiss) private var dismiss

    let pbx: PBX
    let onComplete: () -> Void

    @State private var pairingCode: String? = nil
    @State private var pairingExpiresAt: String? = nil
    @State private var isPolling = false
    @State private var isConnected = false

    private var installCommand: String {
        return "curl -sSL https://api.pbxwatch.com/agent/install | sudo bash"
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 16) {
                    if let err = api.errorMessage {
                        ErrorBanner(message: err)
                    }

                    Card("Pairing Code") {
                        if let pairingCode {
                            Text(pairingCode)
                                .font(.title2)
                                .bold()
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if let pairingExpiresAt {
                                Text("Expires at \(pairingExpiresAt)")
                                    .font(.caption)
                                    .foregroundColor(Theme.textSecondary)
                            }
                            Button("Copy Code") {
                                UIPasteboard.general.string = pairingCode
                            }
                            .buttonStyle(SecondaryButtonStyle())
                        } else {
                            ProgressView()
                        }
                    }

                    Card("Install Agent") {
                        Text("SSH into your PBX server and run the command below to install and pair the agent.")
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
                    }

                    Card("Connection Status") {
                        if isConnected {
                            Text("Agent connected. You can start monitoring.")
                                .font(.headline)
                        } else if isPolling {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("Waiting for agent to connect...")
                            }
                        } else {
                            Text("Not connected yet.")
                                .foregroundColor(Theme.textSecondary)
                        }
                    }
                }
                .padding()
            }
            .background(Theme.background)
            .foregroundColor(Theme.textPrimary)
            .navigationTitle("Pair PBX")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        onComplete()
                        dismiss()
                    }
                    .disabled(!isConnected)
                }
            }
            .onAppear {
                Task { await start() }
            }
        }
    }

    private func start() async {
        api.activePbxId = pbx.id
        if let res = await api.startPairing(pbxId: pbx.id) {
            pairingCode = res.pairingCode
            pairingExpiresAt = res.expiresAt
        }
        await pollStatus()
    }

    private func pollStatus() async {
        isPolling = true
        while !isConnected {
            await api.loadStatus()
            if let status = api.status, status.connected == true {
                isConnected = true
                break
            }
            try? await Task.sleep(nanoseconds: 5_000_000_000)
        }
        isPolling = false
    }
}
