import SwiftUI

struct AlertsView: View {
    @EnvironmentObject var api: APIClient

    var body: some View {
        NavigationView {
            List {
                if let err = api.errorMessage {
                    ErrorBanner(message: err)
                }
                if api.isLoadingAlerts {
                    ProgressView()
                } else if api.alerts.isEmpty {
                    Text("No active alerts")
                } else {
                    ForEach(api.alerts) { alert in
                        HStack {
                            Circle()
                                .fill(color(for: alert.severity))
                                .frame(width: 10, height: 10)
                            VStack(alignment: .leading) {
                                Text(alert.message)
                                Text(format(alert.createdAt))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Alerts")
            .onAppear { Task { await api.loadAlerts() } }
            .onReceive(Timer.publish(every: 15, on: .main, in: .common).autoconnect()) { _ in
                Task { await api.loadAlerts() }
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

    private func format(_ value: String) -> String {
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from: value) {
            return date.formatted(date: .abbreviated, time: .shortened)
        }
        return value
    }
}
