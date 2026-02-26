import SwiftUI

struct DashboardView: View {
    @EnvironmentObject var api: APIClient
    @State private var showAdd = false

    var body: some View {
        NavigationView {
            TabView {
                StatusScreenView()
                    .tabItem { Label("Status", systemImage: "waveform.path.ecg") }

                CallsView()
                    .tabItem { Label("Calls", systemImage: "phone") }

                ExtensionsView()
                    .tabItem { Label("Extensions", systemImage: "person.2") }

                RecordingsView()
                    .tabItem { Label("Recordings", systemImage: "waveform") }

                ControlsView()
                    .tabItem { Label("Controls", systemImage: "slider.horizontal.3") }
            }
            .navigationTitle("PBX Watch")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Sign out") { api.logout() }
                }
            }
            .sheet(isPresented: $showAdd) {
                PBXFormView(mode: .add)
            }
            .onAppear {
                Task {
                    await api.loadPBX()
                    await api.loadStatus()
                    await api.loadCalls()
                    await api.loadExtensions()
                    await api.loadRecordings()
                }
            }
        }
    }
}
