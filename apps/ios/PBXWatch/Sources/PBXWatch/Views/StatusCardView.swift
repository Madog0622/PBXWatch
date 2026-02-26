import SwiftUI

struct StatusCardView: View {
    @EnvironmentObject var api: APIClient

    var body: some View {
        Card("System Status") {
            if api.isLoadingStatus {
                ProgressView()
            } else if let status = api.status {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    StatPill(label: "Connected", value: status.connected == true ? "Yes" : "No")
                    StatPill(label: "Agent Version", value: status.agentVersion ?? "Unknown")
                    StatPill(label: "Last Seen", value: status.agentLastSeen ?? "Unknown")
                }
            } else {
                EmptyState(title: "No Status", subtitle: "Select a PBX to see live status.")
            }
        }
    }
}
