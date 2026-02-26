import SwiftUI

struct ExtensionsView: View {
    @EnvironmentObject var api: APIClient

    var body: some View {
        NavigationView {
            List {
                if let err = api.errorMessage {
                    ErrorBanner(message: err)
                }
                if api.isLoadingExtensions {
                    ProgressView()
                } else if api.extensionsList.isEmpty {
                    Text("No extensions found")
                } else {
                    ForEach(api.extensionsList) { ext in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(ext.summary)
                            Text(ext.raw.prettyPrinted())
                                .font(.system(.caption, design: .monospaced))
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Extensions")
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .foregroundColor(Theme.textPrimary)
            .onAppear { Task { await api.loadExtensions() } }
            .onReceive(Timer.publish(every: 15, on: .main, in: .common).autoconnect()) { _ in
                Task { await api.loadExtensions() }
            }
        }
    }
}
