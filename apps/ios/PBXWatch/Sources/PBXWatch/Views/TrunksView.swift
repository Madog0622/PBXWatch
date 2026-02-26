import SwiftUI

struct TrunksView: View {
    @EnvironmentObject var api: APIClient

    var body: some View {
        NavigationView {
            List {
                if let err = api.errorMessage {
                    ErrorBanner(message: err)
                }
                if api.trunks.isEmpty {
                    Text("No trunks found")
                }
                ForEach(api.trunks) { trunk in
                    HStack {
                        Text(trunk.name)
                        Spacer()
                        Text(trunk.status).foregroundColor(trunk.status == "OK" ? .green : .orange)
                    }
                }
            }
            .navigationTitle("Trunks")
            .onAppear { Task { await api.loadTrunks() } }
            .onReceive(Timer.publish(every: 15, on: .main, in: .common).autoconnect()) { _ in
                Task { await api.loadTrunks() }
            }
        }
    }
}
