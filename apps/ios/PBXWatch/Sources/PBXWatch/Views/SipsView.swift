import SwiftUI

struct SipsView: View {
    @EnvironmentObject var api: APIClient

    var body: some View {
        NavigationView {
            List {
                if let err = api.errorMessage {
                    ErrorBanner(message: err)
                }
                if api.sips.isEmpty {
                    Text("No SIP endpoints")
                }
                ForEach(api.sips) { sip in
                    VStack(alignment: .leading) {
                        Text(sip.endpoint)
                        Text(sip.status).font(.caption).foregroundColor(.secondary)
                    }
                }
            }
            .navigationTitle("SIP")
            .onAppear { Task { await api.loadSips() } }
            .onReceive(Timer.publish(every: 15, on: .main, in: .common).autoconnect()) { _ in
                Task { await api.loadSips() }
            }
        }
    }
}
