import SwiftUI

struct AlertsPreviewView: View {
    @EnvironmentObject var api: APIClient

    var body: some View {
        Card("Alerts") {
            if api.isLoadingAlerts {
                ProgressView()
            } else if api.alerts.isEmpty {
                Text("No active alerts")
                    .foregroundColor(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(api.alerts.prefix(3)) { alert in
                        HStack {
                            Circle()
                                .fill(color(for: alert.severity))
                                .frame(width: 8, height: 8)
                            Text(alert.message)
                                .font(.subheadline)
                            Spacer()
                        }
                    }
                    if api.alerts.count > 3 {
                        Text("View all alerts in the Alerts tab")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
    }

    private func color(for severity: String) -> Color {
        switch severity {
        case "critical": return .red
        case "warning": return .orange
        default: return .blue
        }
    }
}
