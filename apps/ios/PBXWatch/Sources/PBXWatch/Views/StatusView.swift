import SwiftUI

struct StatusView: View {
    @EnvironmentObject var api: APIClient

    var body: some View {
        GroupBox("System Status") {
            if let status = api.status {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Connected: \(status.connected == true ? "Yes" : "No")")
                    Text("Agent Version: \(status.agentVersion ?? "Unknown")")
                    Text("Last Seen: \(status.agentLastSeen ?? "Unknown")")
                }
            } else {
                Text("Select a PBX to load status.")
                    .foregroundColor(.secondary)
            }
        }
        .onAppear {
            Task { await api.loadStatus() }
        }
        .onReceive(Timer.publish(every: 10, on: .main, in: .common).autoconnect()) { _ in
            Task { await api.loadStatus() }
        }
    }
}
