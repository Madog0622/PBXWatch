import SwiftUI

struct CallsView: View {
    @EnvironmentObject var api: APIClient

    var body: some View {
        NavigationView {
            List {
                if let err = api.errorMessage {
                    ErrorBanner(message: err)
                }
                if api.isLoadingCalls {
                    ProgressView()
                } else if api.calls.isEmpty {
                    Text("No active calls")
                } else {
                    ForEach(api.calls) { call in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(call.summary)
                            Text(call.raw.prettyPrinted())
                                .font(.system(.caption, design: .monospaced))
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Calls")
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .foregroundColor(Theme.textPrimary)
            .onAppear { Task { await api.loadCalls() } }
            .onReceive(Timer.publish(every: 10, on: .main, in: .common).autoconnect()) { _ in
                Task { await api.loadCalls() }
            }
        }
    }
}
