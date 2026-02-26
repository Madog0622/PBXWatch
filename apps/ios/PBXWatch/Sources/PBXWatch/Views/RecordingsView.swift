import SwiftUI

struct RecordingsView: View {
    @EnvironmentObject var api: APIClient

    var body: some View {
        NavigationView {
            List {
                if let err = api.errorMessage {
                    ErrorBanner(message: err)
                }
                if api.isLoadingRecordings {
                    ProgressView()
                } else if api.recordings.isEmpty {
                    Text("No recordings found")
                } else {
                    ForEach(api.recordings) { rec in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(rec.summary)
                            Text(rec.raw.prettyPrinted())
                                .font(.system(.caption, design: .monospaced))
                                .foregroundColor(.secondary)
                        }
                    }
                }
                Section {
                    Text("Playback requires secure streaming support on the API.")
                        .font(.caption)
                        .foregroundColor(Theme.textSecondary)
                }
            }
            .navigationTitle("Recordings")
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .foregroundColor(Theme.textPrimary)
            .onAppear { Task { await api.loadRecordings() } }
            .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { _ in
                Task { await api.loadRecordings() }
            }
        }
    }

}
